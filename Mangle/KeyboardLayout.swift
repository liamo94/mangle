import Carbon
import CoreGraphics

enum KeyboardLayout {
    /// The key that types `character` with ⌘ held on the current keyboard layout, or `fallback`
    /// (its US position) when none does. Apps match ⌘ shortcuts by the character, so a
    /// simulated ⌘C or ⌘V has to press whichever key types "c" or "v": on Dvorak, the US "v"
    /// key types "k". Translating with ⌘ held also covers layouts like "Dvorak – QWERTY ⌘"
    /// that switch to QWERTY while ⌘ is down.
    static func keyCode(for character: Character, fallback: CGKeyCode) -> CGKeyCode {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return fallback }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return fallback }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let target = String(character).lowercased()
        let commandState = UInt32((cmdKey >> 8) & 0xFF)
        func types(_ code: CGKeyCode) -> Bool {
            var deadKeys: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), commandState, UInt32(LMGetKbdType()),
                                        OptionBits(1 << kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
            return status == noErr && length > 0 && String(utf16CodeUnits: chars, count: length).lowercased() == target
        }
        // The US position first, so layouts that keep it (QWERTY, AZERTY, Colemak) never move.
        if types(fallback) { return fallback }
        return (0..<128).map { CGKeyCode($0) }.first(where: types) ?? fallback
    }
}
