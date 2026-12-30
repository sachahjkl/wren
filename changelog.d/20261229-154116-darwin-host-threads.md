type: Added

**macOS host threads**: Wren can start named workers with an explicit stack size and read cached stack bounds.
If macOS rejects a stack size, the worker does not start.
