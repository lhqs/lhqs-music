import Foundation

@main
struct SpikeCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())

        guard let subcommand = args.first else {
            printUsage()
            exit(1)
        }

        let rest = Array(args.dropFirst())

        switch subcommand {
        case "scan":
            await ScanCommand.run(args: rest)
        case "play-test":
            await PlayTestCommand.run(args: rest)
        case "-h", "--help", "help":
            printUsage()
        default:
            fputs("Unknown subcommand: \(subcommand)\n\n", stderr)
            printUsage()
            exit(1)
        }
    }

    static func printUsage() {
        let usage = """
        SpikeCLI - Phase 0 verification tool for lhqs-music

        USAGE:
          spike-cli scan <directory> [--limit <n>] [--concurrency <n>]
          spike-cli play-test <file1> [file2 ...] [--auto]

        SUBCOMMANDS:
          scan       Recursively scan a music directory, report extension distribution
                     (including encrypted formats), and benchmark AVURLAsset metadata,
                     FLAC artwork extraction, Chinese mojibake, and throughput.
          play-test  Verify AVAudioEngine + AVAudioPlayerNode multi-format/sample-rate
                     switching, VBR MP3 seek-to-end boundary, and configuration change
                     recovery on output device switch.
        """
        print(usage)
    }
}
