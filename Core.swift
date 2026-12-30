import Foundation

// Grouping rules only. No macOS UI here, so the self-tests can check it.

struct Space: Equatable {
    let id: UInt64
    let isDesktop: Bool   // false = a full-screen app or Split View
    var key = ""          // macOS's own name for it, which survives reordering
}

struct Group: Codable, Equatable {
    var id: Int
    var name: String
    var colour: Int { max(0, id - 1) }    // stays with the group wherever it moves
}

/// The row of desktops with the group each one belongs to.
struct Layout {
    let spaces: [Space]
    let currentID: UInt64
    let groups: [Group]          // never empty
    let homes: [String: Int]     // desktop key -> group id

    func index(of id: UInt64) -> Int? { spaces.firstIndex { $0.id == id } }
    var currentIndex: Int? { index(of: currentID) }

    /// Desktop number at a position. A full-screen app counts with the desktop to its left.
    func desktopNumber(at index: Int) -> Int {
        max(1, spaces.prefix(index + 1).filter { $0.isDesktop }.count)
    }

    func groupIndex(at index: Int) -> Int {
        groups.firstIndex { $0.id == homes[spaces[index].key] } ?? 0
    }

    func groupIndex(of id: UInt64) -> Int? { index(of: id).map { groupIndex(at: $0) } }
    var currentGroup: Int? { currentIndex.map { groupIndex(at: $0) } }

    func members(of group: Int) -> [Int] {
        spaces.indices.filter { groupIndex(at: $0) == group }
    }

    /// The unbroken stretches of the row that belong to a group. Normally one.
    func runs(of group: Int) -> [ClosedRange<Int>] {
        var result: [ClosedRange<Int>] = []
        for i in members(of: group) {
            if let last = result.last, last.upperBound == i - 1 { result[result.count - 1] = last.lowerBound...i }
            else { result.append(i...i) }
        }
        return result
    }

    /// Next (+1) or previous (-1) place in the group, or nil at its edge.
    func neighbour(_ delta: Int) -> UInt64? {
        guard let i = currentIndex else { return nil }
        let mine = members(of: groupIndex(at: i))
        guard let at = mine.firstIndex(of: i), mine.indices.contains(at + delta) else { return nil }
        return spaces[mine[at + delta]].id
    }

    var label: String {
        guard let i = currentIndex else { return "Groups" }
        let g = groupIndex(at: i)
        let m = members(of: g)
        return "\(groups[g].name) \((m.firstIndex(of: i) ?? 0) + 1)/\(m.count)"
    }
}

/// Where a desktop was let go in Mission Control.
enum Drop: Equatable {
    case group(Int)   // on that group's outline (its id)
    case new          // beyond the first or the last outline
    case elsewhere    // not on the row

    /// Between two outlines the nearer one counts, so only the two ends make a new group.
    static func at(_ p: CGPoint, outlines: [(group: Int, rect: CGRect)]) -> Drop {
        guard let left = outlines.map({ $0.rect.minX }).min(), let right = outlines.map({ $0.rect.maxX }).max(),
              let top = outlines.map({ $0.rect.minY }).min(), let bottom = outlines.map({ $0.rect.maxY }).max(),
              p.y > top - 40, p.y < bottom + 40 else { return .elsewhere }
        if p.x < left - 8 || p.x > right + 8 { return .new }
        let near = outlines.min { gap(p.x, $0.rect) < gap(p.x, $1.rect) }
        return near.map { .group($0.group) } ?? .elsewhere
    }

    private static func gap(_ x: CGFloat, _ r: CGRect) -> CGFloat { max(r.minX - x, x - r.maxX, 0) }
}

/// Decides which group each desktop belongs to. Only the desktop you drag can change group, and a
/// drag never leaves a group in two pieces.
enum Homes {
    /// `key` was dropped and the row is now `row`. `fresh` is the id to use for a new group.
    static func drop(_ homes: [String: Int], old: [String], row: [String], key: String, on target: Drop, fresh: Int) -> [String: Int] {
        guard let i = row.firstIndex(of: key), let own = homes[key] else { return homes }
        if old == row && (target == .elsewhere || target == .group(own)) { return homes }    // only a click
        let left = i > 0 ? homes[row[i - 1]] : nil
        let right = i + 1 < row.count ? homes[row[i + 1]] : nil
        let alone = !row.contains { $0 != key && homes[$0] == own }
        func fits(_ group: Int) -> Bool { group == left || group == right || (group == own && alone) }

        var result = homes
        if let left = left, left == right {
            result[key] = left                       // in among one group: anything else would split it
        } else if target == .new {
            result[key] = alone ? own : fresh
        } else if case .group(let wanted) = target, fits(wanted) {
            result[key] = wanted
        } else {
            result[key] = fits(own) ? own : left ?? right ?? own
        }
        return result
    }

    /// The row changed without a drag we could follow. New desktops join the group to their left.
    /// Known ones keep their group, unless you moved them `byHand`: then they join their neighbours.
    static func follow(_ homes: [String: Int], old: [String], new: [String], likely: [String] = [], byHand: Bool = true) -> [String: Int] {
        var result = homes
        let was = old.filter { new.contains($0) }, now = new.filter { old.contains($0) }
        if byHand {
            for key in movedKeys(old: was, new: now, likely: likely).sorted(by: { now.firstIndex(of: $0)! < now.firstIndex(of: $1)! }) {
                result = drop(result, old: was, row: now, key: key, on: .elsewhere, fresh: 0)
            }
        }
        for (i, key) in new.enumerated() where result[key] == nil {
            result[key] = new[..<i].last { result[$0] != nil }.flatMap { result[$0] } ?? new[(i + 1)...].first { result[$0] != nil }.flatMap { result[$0] }
        }
        return result
    }

    /// The fewest desktops that explain the new order. When two neighbours swap, either could
    /// have moved, so `likely` lists the one you picked up first.
    static func movedKeys(old: [String], new: [String], likely: [String]) -> Set<String> {
        guard old != new else { return [] }
        let single = old.filter { key in old.filter { $0 != key } == new.filter { $0 != key } }
        if let one = likely.first(where: { single.contains($0) }) ?? single.first { return [one] }
        // Several moved: keep the longest part still in order, the rest moved.
        let place = Dictionary(old.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
        var best: [[String]] = []
        for key in new {
            let before = best.indices.filter { (place[new[$0]] ?? 0) < (place[key] ?? 0) }.map { best[$0] }.max { $0.count < $1.count } ?? []
            best.append(before + [key])
        }
        return Set(new).subtracting(best.max { $0.count < $1.count } ?? [])
    }
}

/// Works out a new left-to-right order for the desktops. Nobody changes group here.
enum Arrange {
    /// Every group side by side. A group stays where most of it is, and its strays come to it.
    static func gathered(_ row: [String], _ homes: [String: Int]) -> [String] { sequence(row, homes).flatMap { members(row, homes, $0) } }

    /// The whole group moved past its neighbour: -1 to the left, +1 to the right. Nil at the end of the row.
    static func moved(_ group: Int, by step: Int, _ row: [String], _ homes: [String: Int]) -> [String]? {
        var order = sequence(row, homes)
        guard let i = order.firstIndex(of: group), order.indices.contains(i + step) else { return nil }
        order.swapAt(i, i + step)
        return order.flatMap { members(row, homes, $0) }
    }

    /// Group ids from left to right, each placed where its longest stretch starts.
    static func sequence(_ row: [String], _ homes: [String: Int]) -> [Int] {
        var best: [Int: (start: Int, length: Int)] = [:]
        var start = 0
        for i in row.indices {
            if i > 0, homes[row[i]] != homes[row[i - 1]] { start = i }
            let group = homes[row[i]] ?? 0
            if i - start + 1 > best[group]?.length ?? 0 { best[group] = (start, i - start + 1) }
        }
        return best.sorted { $0.value.start < $1.value.start }.map { $0.key }
    }

    private static func members(_ row: [String], _ homes: [String: Int], _ group: Int) -> [String] { row.filter { (homes[$0] ?? 0) == group } }

    /// The next single move that brings the row closer to the wanted order, or nil when it is there.
    static func nextMove(from row: [String], to wanted: [String]) -> (key: String, index: Int)? {
        guard row.count == wanted.count, Set(row) == Set(wanted) else { return nil }
        return zip(row, wanted).enumerated().first { $0.element.0 != $0.element.1 }.map { ($0.element.1, $0.offset) }
    }
}

struct Activation {
    let bundleID: String
    let time: TimeInterval
    let deliberate: Bool   // you had just clicked, or used Cmd+Tab
}

/// Checks where macOS says the row of desktops is, on any size of screen.
enum Row {
    /// Some versions report the middle of each desktop as its corner. Then the desktops seem to hang out
    /// below the list they are in, which settles it. Otherwise try both readings and keep the one that is
    /// centred on the screen. The row itself need not be centred: long names make it lopsided, and with
    /// about eight desktops it runs off the edges, and some desktops can be out of sight. Nil means neither fits, and it is better to draw
    /// nothing than to outline the wrong place.
    static func fit(_ frames: [CGRect], screen: CGRect, list: CGRect? = nil) -> [CGRect]? {
        guard let first = frames.first, first.width > 1, first.height > 1 else { return nil }
        let shifted = frames.map { $0.offsetBy(dx: -$0.width / 2, dy: -$0.height / 2) }
        if let list = list, list.height > 1, list.midX > screen.minX, list.midX < screen.maxX,
           frames.allSatisfy({ $0.maxY > list.maxY + 8 }), shifted.allSatisfy({ $0.maxY <= list.maxY + 8 && $0.maxY > list.minY }),
           shifted.contains(where: { $0.midX > screen.minX && $0.midX < screen.maxX }) {
            return shifted
        }
        let best = [frames, shifted].min { offCentre($0, screen) < offCentre($1, screen) }!
        return offCentre(best, screen) < min(24, first.width / 5) ? best : nil
    }

    /// Where each name begins and ends while macOS shows only names: one more edge than there are names.
    /// Only the middles are known, but names touch, and "Desktop 2" has a known width, so start there.
    static func edges(_ middles: [CGFloat], desktops: [Bool]) -> [CGFloat] {
        let n = middles.count
        guard n > 1, desktops.count == n else { return middles.flatMap { [$0 - 45, $0 + 45] } }
        let halfway = [middles[0] - 45] + zip(middles, middles.dropFirst()).map { ($0 + $1) / 2 } + [middles[n - 1] + 45]
        guard let anchor = desktops.firstIndex(of: true) else { return halfway }
        let pitch = (1..<n).first { desktops[$0] && desktops[$0 - 1] }.map { middles[$0] - middles[$0 - 1] } ?? 90
        var edges = halfway
        edges[anchor] = middles[anchor] - pitch / 2
        for i in anchor..<n { edges[i + 1] = 2 * middles[i] - edges[i] }
        for i in stride(from: anchor - 1, through: 0, by: -1) { edges[i] = 2 * middles[i] - edges[i + 1] }
        return zip(edges, edges.dropFirst()).allSatisfy { $1 - $0 > 24 } ? edges : halfway
    }

    /// The part of an outline that is on the screen, so its name stays in view when the row runs off an edge.
    static func visible(_ rect: CGRect, on screen: CGRect) -> CGRect {
        let part = rect.intersection(screen.insetBy(dx: 4, dy: 0))
        return part.width < 40 ? rect : CGRect(x: part.minX, y: rect.minY, width: part.width, height: rect.height)
    }

    private static func offCentre(_ frames: [CGRect], _ screen: CGRect) -> CGFloat {
        let left = frames.map { $0.midX }.min() ?? 0, right = frames.map { $0.midX }.max() ?? 0
        return abs((left + right) / 2 - screen.midX)
    }
}

enum Lock {
    /// True when an app pulled you out of your group and you should be taken back.
    /// Whatever you do yourself is left alone: swipes, however many, clicks, and keys such as Cmd+Tab.
    ///
    /// Measured on macOS 27.3: when you swipe, the app there gets the focus within 0.1 s of the desktop
    /// changing. When an app pulls you, it activates first and the desktop follows 0.3 to 0.9 s later.
    /// How many places you moved says nothing: several quick swipes arrive as one big jump.
    static func shouldReturn(from: Int?, to: Int?, sinceActivation: TimeInterval?, sinceSwipe: TimeInterval,
                             sinceClick: TimeInterval, sinceKey: TimeInterval, recentReturns: Int) -> Bool {
        guard let from = from, let to = to, from != to, let since = sinceActivation else { return false }
        guard since >= 0.2, since <= 2.0 else { return false }
        guard sinceSwipe > 1.5, sinceClick > 1.0, sinceKey > 1.0 else { return false }
        return recentReturns < 5       // never fight macOS for ever
    }
}

enum Guardian {
    /// True when a guarded app pulled you into another group by itself.
    static func shouldReturn(from: Int?, to: Int?, activation: Activation?, now: TimeInterval,
                             guarded: Set<String>, lastReturn: TimeInterval) -> Bool {
        guard let from = from, let to = to, from != to, let a = activation else { return false }
        guard guarded.contains(a.bundleID), !a.deliberate else { return false }
        // When an app pulls you, it activates and then the desktop slides for a moment.
        // When you swipe, both happen together, because the focus follows you.
        guard now - a.time >= 0.15, now - a.time <= 2.0 else { return false }
        // If it happens again straight away, you probably meant it: let it through.
        return now - lastReturn > 5.0
    }
}

func runSelfTests() -> Bool {
    var ok = true
    func check(_ condition: Bool, _ name: String) {
        print((condition ? "  pass  " : "  FAIL  ") + name)
        if !condition { ok = false }
    }
    // Desktops 1-5 and a full-screen app (100) in A, 6-9 in B, and an empty group C.
    var row = (1...9).map { Space(id: UInt64($0), isDesktop: true, key: "\($0)") }
    row.insert(Space(id: 100, isDesktop: false, key: "f"), at: 5)
    let groups = [Group(id: 1, name: "A"), Group(id: 2, name: "B"), Group(id: 3, name: "C")]
    var homes = Dictionary(uniqueKeysWithValues: row.enumerated().map { ($0.element.key, $0.offset < 6 ? 1 : 2) })
    func at(_ id: UInt64) -> Layout { Layout(spaces: row, currentID: id, groups: groups, homes: homes) }

    check(at(1).currentGroup == 0 && at(5).currentGroup == 0 && at(100).currentGroup == 0, "first group holds its desktops")
    check(at(6).currentGroup == 1, "desktop 6 is in the second group")
    check(at(5).neighbour(1) == 100, "next from desktop 5 is the full-screen app")
    check(at(100).neighbour(1) == nil, "next stops at the end of the group")
    check(at(6).neighbour(-1) == nil && at(1).neighbour(-1) == nil && at(9).neighbour(1) == nil, "edges stop you")
    check(at(7).label == "B 2/4", "menu bar label")
    check(at(999).currentGroup == nil, "unknown desktop is handled")
    check(at(1).members(of: 2).isEmpty && at(1).runs(of: 2).isEmpty, "an empty group stays, with nothing in it")
    check(at(1).runs(of: 0) == [0...5] && at(1).runs(of: 1) == [6...9], "each group is one stretch")
    homes["3"] = 2
    check(at(1).runs(of: 0) == [0...1, 3...5], "a desktop given to another group splits the outline")
    check(at(2).neighbour(1) == 4, "moving inside a split group skips the other one's desktop")

    let ab = ["a": 1, "b": 1, "c": 1, "d": 2, "e": 2]
    let abOrder = ["a", "b", "c", "d", "e"]
    func after(_ new: [String], _ dragged: String? = nil) -> String {
        let h = Homes.follow(ab, old: abOrder, new: new, likely: dragged.map { [$0] } ?? [])
        return new.map { "\(h[$0] ?? 0)" }.joined()
    }
    check(after(abOrder) == "11122", "nothing changed, groups stay")
    check(after(["b", "c", "a", "d", "e"]) == "11122", "reordering inside a group keeps it")
    check(after(["b", "c", "d", "a", "e"]) == "11222", "dragging one into the other group moves only that one")
    check(after(["b", "c", "d", "e", "a"]) == "11222", "without the pointer, one moved past the other group joins it")
    check(after(["d", "a", "b", "c", "e"]) == "11112", "and the same in front of it")
    check(after(["a", "b", "d", "c", "e"], "c") == "11222", "swapping at the edge follows the one you dragged")
    check(after(["a", "b", "d", "c", "e"], "d") == "11112", "and the other way round")
    check(after(["a", "c", "d", "e"]) == "1122", "closing a desktop changes no group")
    check(after(["d", "e"]) == "22", "closing a whole group leaves the other alone")
    check(after(["a", "b", "x", "c", "d", "e"]) == "111122", "a new desktop joins the group to its left")
    check(after(["a", "b", "c", "d", "e", "x"]) == "111222", "a new desktop at the end joins the last group")
    check(Homes.follow(ab, old: ["d", "e"], new: abOrder) == ab, "a desktop that comes back keeps its group")
    check(Homes.follow(ab, old: abOrder, new: ["e", "a", "b", "c", "d"], byHand: false) == ab, "macOS reordering by itself changes no group")

    // Dropping by pointer. A has two desktops, B has one, C has two.
    let abc = ["a": 1, "b": 1, "c": 2, "d": 3, "e": 3]
    func drop(_ row: String, _ key: String, _ target: Drop) -> String {
        let new = row.map { String($0) }
        let h = Homes.drop(abc, old: abOrder, row: new, key: key, on: target, fresh: 9)
        return new.map { "\(h[$0] ?? 0)" }.joined()
    }
    check(drop("abcde", "b", .group(2)) == "12233", "dropping on a group with one desktop joins it, even if the order stays the same")
    check(drop("acbde", "b", .group(2)) == "12233", "and from its other side")
    check(drop("abdce", "d", .group(2)) == "11223", "dropping on it from the other group joins it")
    check(drop("abdce", "c", .group(3)) == "11333", "a group's only desktop can join another group")
    check(drop("bcdea", "a", .new) == "12339", "dropping past the last group makes a new group")
    check(drop("eabcd", "e", .new) == "91123", "dropping before the first group makes a new group")
    check(drop("abcde", "e", .new) == "11239", "the last desktop pulled out to the right makes a new group")
    check(drop("abdec", "c", .new) == "11332", "a group's only desktop stays its own group at the end")
    check(drop("abcde", "c", .elsewhere) == "11233" && drop("abcde", "b", .group(1)) == "11233", "a click changes nothing")
    let boxes: [(group: Int, rect: CGRect)] = [(1, CGRect(x: 100, y: 30, width: 200, height: 100)), (2, CGRect(x: 310, y: 30, width: 90, height: 100))]
    check(Drop.at(CGPoint(x: 350, y: 80), outlines: boxes) == .group(2), "the pointer on an outline picks that group")
    check(Drop.at(CGPoint(x: 303, y: 80), outlines: boxes) == .group(1), "between two outlines the nearer one counts")
    check(Drop.at(CGPoint(x: 60, y: 80), outlines: boxes) == .new && Drop.at(CGPoint(x: 450, y: 80), outlines: boxes) == .new, "beyond either end makes a new group")
    check(Drop.at(CGPoint(x: 350, y: 500), outlines: boxes) == .elsewhere, "far below the row is not a drop on a group")
    var whole = true
    for from in 0..<5 { for to in 0..<5 { for target in [Drop.group(1), .group(2), .group(3), .new, .elsewhere] {
        var new = abOrder
        let key = new.remove(at: from)
        new.insert(key, at: to)
        let h = Homes.drop(abc, old: abOrder, row: new, key: key, on: target, fresh: 9)
        if abOrder.contains(where: { $0 != key && h[$0] != abc[$0] }) { whole = false }
        var stretches: [Int] = []
        for k in new where stretches.last != h[k] { stretches.append(h[k] ?? 0) }
        if Set(stretches).count != stretches.count { whole = false }
    } } }
    check(whole, "no possible drop splits a group or changes another desktop")
    // Every possible single drag: at most the dragged desktop may change group.
    var steady = true
    for from in 0..<5 { for to in 0..<5 {
        var new = abOrder
        let key = new.remove(at: from)
        new.insert(key, at: to)
        let h = Homes.follow(ab, old: abOrder, new: new, likely: [key])
        if abOrder.contains(where: { $0 != key && h[$0] != ab[$0] }) { steady = false }
    } }
    check(steady, "no drag ever changes the group of another desktop")

    // Moving whole groups
    func arranged(_ row: [String]?) -> String { (row ?? ["none"]).joined() }
    check(arranged(Arrange.moved(1, by: 1, abOrder, abc)) == "cabde", "a group moves right past its neighbour")
    check(arranged(Arrange.moved(3, by: -1, abOrder, abc)) == "abdec", "a group moves left past its neighbour")
    check(Arrange.moved(1, by: -1, abOrder, abc) == nil && Arrange.moved(3, by: 1, abOrder, abc) == nil, "the outer groups stop at the ends")
    check(Arrange.moved(8, by: 1, abOrder, abc) == nil, "an empty group has nothing to move")
    check(arranged(Arrange.gathered(["a", "d", "b", "c", "e"], abc)) == "abdec", "strays come back to their group")
    check(Arrange.gathered(abOrder, abc) == abOrder, "a tidy row is left alone")
    var reached = true
    for wanted in [["c", "a", "b", "d", "e"], ["e", "d", "c", "b", "a"], ["d", "e", "a", "b", "c"]] {
        var now = abOrder, steps = 0
        while let move = Arrange.nextMove(from: now, to: wanted), steps < 10 {
            now.removeAll { $0 == move.key }
            now.insert(move.key, at: move.index)
            steps += 1
        }
        if now != wanted || steps > 4 { reached = false }
    }
    check(reached, "single moves reach any order in a few steps")
    check(Arrange.nextMove(from: ["a", "b"], to: ["a", "c"]) == nil, "a desktop that vanished stops the moving")

    // The row on many screens: laptop, notch, 4K, ultrawide, and a second screen to the left.
    var fits = true
    for screen in [CGRect(x: 0, y: 0, width: 1280, height: 800), CGRect(x: 0, y: 0, width: 1496, height: 967),
                   CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: 0, y: 0, width: 2560, height: 1440),
                   CGRect(x: 0, y: 0, width: 3440, height: 1440), CGRect(x: -1920, y: 0, width: 1920, height: 1080)] {
        for count in [1, 2, 6, 16] {
            let w = min(screen.width / 8.8, screen.width * 0.9 / CGFloat(count)), h = w * screen.height / screen.width + 34
            for pitch in [w, w * 0.45] {   // full row, then the small row with names only
                let truth = (0..<count).map { i in
                    CGRect(x: screen.midX + (CGFloat(i) - CGFloat(count - 1) / 2) * pitch - w / 2, y: 27, width: w, height: h)
                }
                let centres = truth.map { $0.offsetBy(dx: w / 2, dy: h / 2) }
                for reported in [truth, centres] {
                    guard let got = Row.fit(reported, screen: screen) else { fits = false; continue }
                    if zip(got, truth).contains(where: { abs($0.minX - $1.minX) > 0.5 || abs($0.minY - $1.minY) > 0.5 }) { fits = false }
                }
            }
        }
    }
    check(fits, "the row lines up on every screen size, with 1 to 16 desktops")
    let odd = [CGRect(x: 100, y: 27, width: 170, height: 129), CGRect(x: 270, y: 27, width: 170, height: 129)]
    check(Row.fit(odd, screen: CGRect(x: 0, y: 0, width: 1496, height: 967)) == nil, "a row in the wrong place is not outlined")
    // Measured on macOS 27.3 with 8 desktops: long names, then pictures starting off the left edge
    let wide = CGRect(x: 0, y: 0, width: 1496, height: 967)
    let named: [CGFloat] = [308, 408, 496, 570, 729, 889, 979, 1127]
    let names = Row.fit(named.map { CGRect(x: $0, y: -5, width: 169, height: 129) }, screen: wide, list: CGRect(x: 0, y: 0, width: 1496, height: 67))
    check(names?.map { $0.midX } == named, "a lopsided row of names is found")
    let pictures = Row.fit([63, 234, 405, 577, 748, 919, 1090, 1262].map { CGRect(x: $0, y: 91, width: 169, height: 129) }, screen: wide,
                           list: CGRect(x: 0, y: 0, width: 1496, height: 159))
    check(pictures?.first?.midX == 63 && pictures?.last?.midX == 1262, "a row that starts off the screen is found")
    // Measured when the pointer enters the row in the middle: the row slides, and the first desktop is off the screen
    let slid = [-108, 63, 234, 405, 576, 748, 919, 1090].map { CGRect(x: $0, y: 91, width: 169, height: 129) }
    let strip = CGRect(x: 0, y: 0, width: 1496, height: 159)
    check(zip(Row.fit(slid, screen: wide, list: strip) ?? [], [-193, -22, 149, 320, 491, 663, 834, 1005]).filter { abs($0.minX - $1) < 2 }.count == 8,
          "a row with a desktop off the left edge is found")
    let right = slid.map { $0.offsetBy(dx: 1496 - 982 + 108, dy: 0) }
    check(Row.fit(right, screen: wide, list: strip)?.count == 8, "a row with a desktop off the right edge is found")
    check(Row.fit(slid.map { $0.offsetBy(dx: 1496, dy: 0) }, screen: wide, list: strip.offsetBy(dx: 1496, dy: 0)) == nil, "a row on another screen is not used")
    check(Row.visible(CGRect(x: -189, y: 29, width: 504, height: 125), on: wide) == CGRect(x: 4, y: 29, width: 311, height: 125), "an outline is cut at the edge of the screen")
    check(Row.visible(CGRect(x: -189, y: 29, width: 160, height: 125), on: wide).minX == -189, "an outline that is off the screen stays there")
    let edges = Row.edges(named, desktops: [false, false, false, true, false, true, true, false])
    check(zip(edges, [267, 349, 467, 525, 615, 843, 935, 1023, 1231]).allSatisfy { abs($0 - $1) < 6 }, "each name's edges are found, however long it is")
    check(Row.edges([100, 200, 300], desktops: [false, false, false]) == [55, 150, 250, 345], "without a plain desktop, names meet halfway")

    func pulled(_ from: Int = 0, _ to: Int = 1, activation: TimeInterval? = 0.42, swipe: TimeInterval = 99,
                click: TimeInterval = 9, key: TimeInterval = 9, returns: Int = 0) -> Bool {
        Lock.shouldReturn(from: from, to: to, sinceActivation: activation, sinceSwipe: swipe, sinceClick: click, sinceKey: key, recentReturns: returns)
    }
    check(pulled() && pulled(activation: 0.33) && pulled(activation: 0.89), "an app pulling you out of a locked group is undone")
    check(!pulled(0, 0), "an app moving you inside your group is allowed")
    check(!pulled(activation: 0.0) && !pulled(activation: 0.05) && !pulled(activation: 0.102), "a swipe out of the group is never undone")
    check(!pulled(activation: nil) && !pulled(activation: 30), "a swipe to a desktop with no new app is never undone")
    check(!pulled(activation: 0.6, swipe: 0.4), "several quick swipes are never undone")
    check(!pulled(click: 0.4), "clicking your way out of a locked group is allowed")
    check(!pulled(key: 0.5), "Cmd+Tab out of a locked group is allowed")
    check(!pulled(returns: 5), "the lock never fights for ever")

    let xcode = "com.apple.dt.Xcode"
    func returns(_ app: String, _ from: Int, _ to: Int, deliberate: Bool = false,
                 now: TimeInterval = 101, last: TimeInterval = 0) -> Bool {
        Guardian.shouldReturn(from: from, to: to,
                              activation: Activation(bundleID: app, time: 100, deliberate: deliberate),
                              now: now, guarded: [xcode], lastReturn: last)
    }
    check(returns(xcode, 0, 1), "Xcode pulling you to another group is undone")
    check(!returns(xcode, 0, 0), "Xcode moving inside the group is allowed")
    check(!returns(xcode, 0, 1, deliberate: true), "choosing Xcode yourself is allowed")
    check(!returns("com.apple.Safari", 0, 1), "other apps are allowed")
    check(!returns(xcode, 0, 1, now: 110), "an old activation is ignored")
    check(!returns(xcode, 0, 1, now: 100.02), "swiping to a desktop where Xcode is open is allowed")
    check(returns(xcode, 0, 1, now: 100.4), "Xcode opening and sliding you away is undone")
    check(!returns(xcode, 0, 1, last: 98), "a second try straight away is allowed")
    return ok
}
