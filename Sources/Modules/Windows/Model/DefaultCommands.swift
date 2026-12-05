enum DefaultCommands {
    private typealias Box = (Int, Int, Int, Int)
    private static let div = CommandDef(kind: .divider, name: "", special: nil, keyCode: -1, modifiers: 0, shortcutOn: false, target: [], activation: [], inGreen: true, inMenu: true)
    private static func c(_ name: String, _ key: Int, _ t: Box, _ a: Box...) -> CommandDef {
        CommandDef(kind: .custom, name: name, special: nil, keyCode: key, modifiers: 6144, shortcutOn: true,
                   target: [GridRect(t.0, t.1, t.2, t.3)], activation: a.map { GridRect($0.0, $0.1, $0.2, $0.3) }, inGreen: true, inMenu: true)
    }
    private static func s(_ name: String, _ type: SpecialType, _ key: Int, _ mods: Int = 6144, inGreen: Bool = true) -> CommandDef {
        CommandDef(kind: .special, name: name, special: type, keyCode: key, modifiers: mods, shortcutOn: true, target: [], activation: [], inGreen: inGreen, inMenu: true)
    }
    private static let displays = [div, s("nextDisplay", .nextDisplay, 124, 6400), s("previousDisplay", .previousDisplay, 123, 6400), div]
    private static let tail = [s("center", .center, 8), s("restore", .restore, 51)]

    static let horizontal: [CommandDef] = [
        c("left", 123, (0, 0, 12, 12), (0, 3, 1, 6)), c("right", 124, (12, 0, 12, 12), (23, 3, 1, 6)),
        c("up", 126, (0, 0, 24, 6), (0, 1, 1, 2), (23, 1, 1, 2)), c("down", 125, (0, 6, 24, 6), (0, 9, 1, 2), (23, 9, 1, 2)), div,
        c("topLeft", 32, (0, 0, 12, 6), (0, 0, 1, 1)), c("topRight", 34, (12, 0, 12, 6), (23, 0, 1, 1)),
        c("bottomLeft", 38, (0, 6, 12, 6), (0, 11, 1, 1)), c("bottomRight", 40, (12, 6, 12, 6), (23, 11, 1, 1)), div,
        c("leftThird", 2, (0, 0, 8, 12), (1, 11, 6, 1)), c("centerThird", 3, (8, 0, 8, 12), (9, 11, 6, 1)), c("rightThird", 5, (16, 0, 8, 12), (17, 11, 6, 1)), div,
        c("leftTwoThirds", 14, (0, 0, 16, 12), (7, 11, 2, 1)), c("centerTwoThirds", 15, (4, 0, 16, 12), (11, 10, 2, 1)), c("rightTwoThirds", 17, (8, 0, 16, 12), (15, 11, 2, 1)),
    ] + displays + [c("maximize", 36, (0, 0, 24, 12), (1, 0, 22, 1))] + tail + [s("stayOnTop", .stayOnTop, 126, 6400, inGreen: false)]

    static let vertical: [CommandDef] = [
        c("left", 123, (0, 0, 6, 24), (1, 23, 5, 1)), c("right", 124, (6, 0, 6, 24), (6, 23, 5, 1)),
        c("up", 126, (0, 0, 12, 12), (0, 1, 1, 4), (11, 1, 1, 4)), c("down", 125, (0, 12, 12, 12), (0, 19, 1, 4), (11, 19, 1, 4)), div,
        c("topLeft", 32, (0, 0, 6, 12), (0, 0, 1, 1)), c("topRight", 34, (6, 0, 6, 12), (11, 0, 1, 1)),
        c("bottomLeft", 38, (0, 12, 6, 12), (0, 23, 1, 1)), c("bottomRight", 40, (6, 12, 6, 12), (11, 23, 1, 1)), div,
        c("topThird", 2, (0, 0, 12, 8), (0, 5, 1, 3), (11, 5, 1, 3)), c("centerThird", 3, (0, 8, 12, 8), (0, 10, 1, 4), (11, 10, 1, 4)), c("bottomThird", 5, (0, 16, 12, 8), (0, 16, 1, 3), (11, 16, 1, 3)), div,
        c("topTwoThirds", 14, (0, 0, 12, 16), (0, 8, 1, 2), (11, 8, 1, 2)), c("centerTwoThirds", 15, (0, 4, 12, 16), (1, 11, 1, 2), (10, 11, 1, 2)), c("bottomTwoThirds", 17, (0, 8, 12, 16), (0, 14, 1, 2), (11, 14, 1, 2)),
    ] + displays + [c("maximize", 36, (0, 0, 12, 24), (1, 0, 10, 1))] + tail
}
