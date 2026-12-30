import Foundation
import IOKit
import GameController

/// Passive read-only HID + GameController probe.
/// Inspects IOKit `IOHIDDevice` registry properties (zero Input Monitoring prompts) and `GCController`.
public enum ControllerProbe {
    /// Known PlayStation controller Product IDs under Sony Vendor ID `0x054C`
    /// that require the CrossOver / Wine `Services\winebus` XInput triad.
    public static let sonyVendorID = 0x054C
    public static let sonyWinebusProductIDs: Set<Int> = [
        0x0CE6, // DualSense
        0x0DF2, // DualSense Edge
        0x05C4, // DualShock 4 v1
        0x09CC, // DualShock 4 v2
    ]

    public static func classifyNeedsWinebusFix(vendorID: Int?, productID: Int?, name: String) -> Bool {
        if let v = vendorID, v == sonyVendorID {
            if let p = productID {
                return sonyWinebusProductIDs.contains(p)
            }
            return true
        }
        let lower = name.lowercased()
        return lower.contains("dualsense") || lower.contains("dualshock")
    }

    public static func friendlyModelName(vendorID: Int?, productID: Int?, fallback: String) -> String {
        switch (vendorID, productID) {
        case (0x054C, 0x0CE6): "Sony DualSense"
        case (0x054C, 0x0DF2): "Sony DualSense Edge"
        case (0x054C, 0x05C4), (0x054C, 0x09CC): "Sony DualShock 4"
        case (0x045E, 0x0B13), (0x045E, 0x0B12), (0x045E, 0x02FD), (0x045E, 0x02EA): "Xbox Wireless Controller"
        case (0x057E, 0x2009): "Nintendo Switch Pro Controller"
        default: fallback
        }
    }

    public static func probe() -> [ControllerTelemetry] {
        var controllers: [ControllerTelemetry] = []
        var seenKeys: Set<String> = []

        // 1. Passive read-only IOKit IOHIDDevice scan (Generic Desktop 0x01: Joystick 4, GamePad 5, Multi-axis 8).
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &iterator) == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            var service = IOIteratorNext(iterator)
            while service != 0 {
                defer {
                    IOObjectRelease(service)
                    service = IOIteratorNext(iterator)
                }
                let usagePage = ioKitInt(service, "PrimaryUsagePage")
                let usage = ioKitInt(service, "PrimaryUsage")
                guard usagePage == 1, let usage, [4, 5, 8].contains(usage) else { continue }

                let vendorID = ioKitInt(service, "VendorID")
                let productID = ioKitInt(service, "ProductID")
                let rawProduct = ioKitString(service, "Product") ?? "HID Gamepad"
                let name = friendlyModelName(vendorID: vendorID, productID: productID, fallback: rawProduct)
                let transport = ioKitString(service, "Transport") ?? "HID"
                let dedup = "\(vendorID ?? 0):\(productID ?? 0):\(name)"
                guard seenKeys.insert(dedup).inserted else { continue }

                controllers.append(ControllerTelemetry(
                    id: "hid-\(dedup)",
                    name: name,
                    vendorID: vendorID,
                    productID: productID,
                    transport: transport,
                    source: "IOKit HID",
                    isExtendedGamepad: true,
                    needsWinebusXInputFix: classifyNeedsWinebusFix(vendorID: vendorID, productID: productID, name: name)
                ))
            }
        }

        // 2. GameController framework paired controllers.
        for (idx, gc) in GCController.controllers().enumerated() {
            let name = gc.vendorName ?? gc.productCategory
            if controllers.contains(where: {
                $0.name.localizedCaseInsensitiveContains(name) || name.localizedCaseInsensitiveContains($0.name)
            }) {
                continue
            }
            controllers.append(ControllerTelemetry(
                id: "gc-\(idx)-\(name)",
                name: name,
                vendorID: nil,
                productID: nil,
                transport: "GameController",
                source: "GCController",
                isExtendedGamepad: gc.extendedGamepad != nil,
                needsWinebusXInputFix: classifyNeedsWinebusFix(vendorID: nil, productID: nil, name: name)
            ))
        }

        return controllers
    }

    private static func ioKitInt(_ service: io_registry_entry_t, _ key: String) -> Int? {
        guard let val = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return (val as? NSNumber)?.intValue
    }

    private static func ioKitString(_ service: io_registry_entry_t, _ key: String) -> String? {
        guard let val = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return val as? String
    }
}
