import AppKit
try FileTests().testConflict()
try FileTests().testRoundTrip()
var index=Index()
let sample="# 中文\n```\n# example\n```\n## End" as NSString
index.update(sample,range:NSMakeRange(0,sample.length),delta:sample.length)
precondition(index.outline.map{$0.title}==["中文","End"])
print("PASS files, conflict, encoding, outline")
