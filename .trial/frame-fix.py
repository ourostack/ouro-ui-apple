import sys
r=sys.argv[1]
def sub(p,a,b):
    s=open(r+p).read(); assert s.count(a)==1,(p,a,s.count(a)); open(r+p,'w').write(s.replace(a,b))
I='Sources/OuroIdeas/Ideas.swift'; S='Sources/OuroIdeas/IdeasSpot.swift'
sub(I,'    public private(set) var landing: Landing?\n','''    public private(set) var landing: Landing?
    /// Goes up each time the person is taken somewhere, so leaving one frame never takes down the next.
    private(set) var visit = 0
''')
sub(I,'''        guard let spot = spot(of: id), let show else { return }
        if let mine''','''        guard let spot = spot(of: id), let show else { return }
        visit += 1
        if let mine''')
sub(S,'''                IdeasFrame(ideas: ideas, landing: landing).onDisappear { ideas.left(spot) }
''','''                IdeasFrame(ideas: ideas, landing: landing).modifier(IdeasLeaving(visit: ideas.visit) {
                    if ideas.visit == $0 { ideas.left(spot) }
                })
''')
sub(S,'''/// The pencil drawing over the thing, which then colours in.
''','''/// Says when the person leaves something they were taken to. Closing the board over it can report it gone before it has
/// been on screen at all, so only what stayed there for a moment has been left.
private struct IdeasLeaving: ViewModifier {
    let visit: Int
    let left: @MainActor (_ visit: Int) -> Void
    @State private var stayed: Int?

    func body(content: Content) -> some View {
        content
            .task(id: visit) { if (try? await Task.sleep(for: .milliseconds(500))) != nil { stayed = visit } }
            .onDisappear { if let stayed { left(stayed) } }
    }
}

/// The pencil drawing over the thing, which then colours in.
''')
