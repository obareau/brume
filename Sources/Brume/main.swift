import Foundation

if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }
if CommandLine.arguments.contains("--selftest-reseau") { exit(SelfTest.network()) }
if CommandLine.arguments.contains("--selftest-sorties") { exit(SelfTest.outputs()) }
BrumeApp.main()
