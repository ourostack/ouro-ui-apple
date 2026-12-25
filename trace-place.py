import re
p='Sources/OuroHX/Components/OuroMessage.swift'; s=open(p).read()
a="            } action: { was, now in\n                past = now.past\n"
assert s.count(a)==1
s=s.replace(a,a+'                print("PLACE top \\(was.top) -> \\(now.top) room \\(was.room) -> \\(now.room) atEnd \\(now.atEnd) past \\(now.past) still \\(still) was atEnd \\(atEnd)")\n')
b="top: CGFloat }"; assert s.count(b)==1
s=s.replace(b,"top: CGFloat, content: CGFloat = 0 }").replace("top: geometry.contentOffset.y)","top: geometry.contentOffset.y, content: geometry.contentSize.height)").replace('atEnd \\(now.atEnd) past','content \\(was.content) -> \\(now.content) atEnd \\(now.atEnd) past')
open(p,'w').write(s)
