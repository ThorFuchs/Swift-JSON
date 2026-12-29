// SPDX-License-Identifier: Apache-2.0
/// The open containers of a direct reader or emitter. The innermost one, which every
/// value touches, is stored inline; only the containers around it live in an array.
struct JSONFrameStack<Frame> {
    private var outer: [Frame] = []
    /// The innermost frame. Meaningful only while the stack is not empty.
    var top: Frame
    private(set) var count = 0

    /// An empty stack; `idle` fills `top` until the first push.
    init(idle: Frame) { top = idle }

    @inline(__always) var isEmpty: Bool { count == 0 }

    @inline(__always) mutating func push(_ frame: Frame) {
        if count > 0 { outer.append(top) }
        top = frame; count &+= 1
    }
    /// Removes the innermost frame; the stack must not be empty.
    @inline(__always) mutating func pop() {
        precondition(count > 0)
        count &-= 1
        if count > 0 { top = outer.removeLast() }
    }
    /// The frames from the outermost to the innermost.
    var all: [Frame] { count > 0 ? outer + [top] : [] }
}
