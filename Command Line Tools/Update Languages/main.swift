import Foundation

/// **THIS IS NOT PART OF THE MAIN APP - IT'S A COMMAND LINE UTILITY**

guard CommandLine.arguments.count > 1 else {
    print("Usage: languages <path to the wikipedia-ios project folder>")
    exit(1)
}

do {
    try await WikipediaLanguageCommandLineUtility(path: CommandLine.arguments[1]).run()
} catch {
    print("Error: \(error)")
    exit(1)
}
