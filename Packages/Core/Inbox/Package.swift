// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Inbox",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "Inbox", targets: ["Inbox"]),
    ],
    targets: [
        .target(name: "Inbox"),
        .testTarget(
            name: "InboxTests",
            dependencies: ["Inbox"],
        ),
    ],
)
