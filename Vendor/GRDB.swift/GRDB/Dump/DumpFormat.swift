

































public protocol DumpFormat {
    
    
    
    
    
    
    mutating func writeRow(
        _ db: Database,
        statement: Statement,
        to stream: inout DumpStream) throws
    
    
    
    
    
    
    
    mutating func finalize(
        _ db: Database,
        statement: Statement,
        to stream: inout DumpStream)
}


struct StandardOutputStream: TextOutputStream {
    func write(_ string: String) {
        print(string, terminator: "")
    }
}




public struct DumpStream {
    var base: any TextOutputStream
    var needsMarginLine = false
    
    init(_ base: (any TextOutputStream)?) {
        self.base = base ?? StandardOutputStream()
    }
    
    
    public mutating func margin() {
        needsMarginLine = true
    }
}

extension DumpStream: TextOutputStream {
    public mutating func write(_ string: String) {
        if needsMarginLine && !string.isEmpty {
            needsMarginLine = false
            if string.first != "\n" {
                base.write("\n")
            }
        }
        base.write(string)
    }
}

extension TextOutputStream {
    mutating func writeln(_ string: String) {
        write(string)
        write("\n")
    }
}

extension String {
    func leftPadding(toLength newLength: Int, withPad padString: String) -> String {
        precondition(padString.count == 1)
        if count < newLength {
            return String(repeating: padString, count: newLength - count) + self
        } else {
            let startIndex = index(startIndex, offsetBy: count - newLength)
            return String(self[startIndex...])
        }
    }
}
