extension Error {

    /// What a command prints after the path it was given: `No such file
    /// or directory`. A ``FileSystemError`` carries the resolved path,
    /// which in a sandbox is the host's, so it never goes in a message.
    public var shellReason: String {
        (self as? FileSystemError)?.shellMessage() ?? "\(self)"
    }
}
