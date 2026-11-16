import ApplicationServices

public enum CFCast {
    public static func element(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    public static func axValue(_ value: CFTypeRef?) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXValue.self)
    }

    public static func dictionary(_ value: CFTypeRef?) -> CFDictionary? {
        guard let value, CFGetTypeID(value) == CFDictionaryGetTypeID() else { return nil }
        return unsafeDowncast(value, to: CFDictionary.self)
    }
}
