type: Fixed

**Visible error dialog and non-zero exit code when graphics startup fails.** When the graphics driver cannot start the renderer or no window opens, Wren logs and prints the exact driver error and exits with status 1. On Windows without a console, Wren also displays a native error dialog explaining how to update the driver.
