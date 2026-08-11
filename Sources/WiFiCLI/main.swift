import Foundation

let application = WiFiCLIApplication()
let result = application.execute(arguments: Array(CommandLine.arguments.dropFirst()))

if !result.stdout.isEmpty {
    FileHandle.standardOutput.write(Data(result.stdout.utf8))
    FileHandle.standardOutput.write(Data([0x0a]))
}

if !result.stderr.isEmpty {
    FileHandle.standardError.write(Data(result.stderr.utf8))
    FileHandle.standardError.write(Data([0x0a]))
}

exit(result.exitCode)
