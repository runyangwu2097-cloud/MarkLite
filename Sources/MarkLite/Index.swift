import Foundation
struct Heading:Equatable {
let title:String
var offset:Int
let level:Int
}
struct Index {
var headings=[Heading]()
var fences=[Int]()
private static let markers=try! NSRegularExpression(pattern:#"(?m)^ {0,3}(?:(#{1,6})[ \t]+([^\r\n]+)|```|~~~)"#)
mutating func update(_ text:NSString,range:NSRange,delta:Int){
let end=NSMaxRange(range)-delta
headings.removeAll{$0.offset>=range.location && $0.offset<end}
fences.removeAll{$0>=range.location && $0<end}
for i in headings.indices where headings[i].offset>=end{headings[i].offset+=delta}
for i in fences.indices where fences[i]>=end{fences[i]+=delta}
for m in Self.markers.matches(in:text as String,range:range){
if m.range(at:1).location==NSNotFound{fences.append(m.range.location)}
else{headings.append(Heading(title:text.substring(with:m.range(at:2)),offset:m.range.location,level:m.range(at:1).length))}
}
headings.sort{$0.offset<$1.offset};fences.sort()
}
func code(_ offset:Int)->Bool{
var lo=0,hi=fences.count
while lo<hi{let mid=(lo+hi)/2;if fences[mid]<offset{lo=mid+1}else{hi=mid}}
return lo%2==1 || (lo<fences.count && fences[lo]==offset)
}
var outline:[Heading]{headings.filter{!code($0.offset)}}
}
