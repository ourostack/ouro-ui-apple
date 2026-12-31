import sys
r=sys.argv[1]
def sub(p,a,b):
    s=open(r+p).read(); assert s.count(a)==1,(p,a,s.count(a)); open(r+p,'w').write(s.replace(a,b))
I='Sources/OuroIdeas/Ideas.swift'; S='Sources/OuroIdeas/IdeasSpot.swift'
s=open(r+I).read()
s+='''
func ideasTrace(_ words: String) {
    let line = Data("\\(Date().timeIntervalSince1970) \\(words)\\n".utf8), path = "/tmp/ideastrace.log"
    if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
    if let file = FileHandle(forWritingAtPath: path) { file.seekToEndOfFile(); file.write(line); try? file.close() }
}
'''
open(r+I,'w').write(s)
sub(I,'        if landing?.spot == spot { landing = nil }','        ideasTrace("left, landing \\(landing != nil)")\n        if landing?.spot == spot { landing = nil }')
sub(I,'        show(spot)\n        await saw([id])','        ideasTrace("show")\n        show(spot)\n        ideasTrace("shown")\n        await saw([id])')
sub(S,'IdeasFrame(ideas: ideas, landing: landing)','IdeasFrame(ideas: ideas, landing: landing).onAppear { ideasTrace("frame appears") }.onDisappear { ideasTrace("frame disappears") }')
