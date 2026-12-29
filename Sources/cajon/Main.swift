import CajonMac

@main
struct Main {
    static func main() {
        CommandLineTool.main(Array(CommandLine.arguments.dropFirst()))
    }
}
