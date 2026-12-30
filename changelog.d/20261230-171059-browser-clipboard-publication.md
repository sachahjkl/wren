type: Fixed

**Browser clipboard requests**: On Linux, Windows and macOS, selection and image copies prepare their data in the background. Trame confirms each write in request order. HTML keeps its source address, and image-only copies offer no text. An explicit empty text format stays available. A form cut keeps the selection when publication fails. Moving a tab to another window no longer leaves its clipboard promise pending.
