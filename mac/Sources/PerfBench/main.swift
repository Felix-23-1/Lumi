import TabyCore
KeychainApiKeyStore.memoryOnly = true  // nie den echten Schlüsselbund anfassen
try await PerfBench.run(dir: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/Volumes/New/tmp-build/perf-data")
