# Network timing

The network clock can report simultaneous events. A connection can contain another phase.
Each measured phase gets its own lane on the same clock. A combined lane would require dropping or shortening measurements.
Keep zero durations as numbers. The total summarizes the request and is not another phase.

Use the phase name as the stable row identity. Rows can appear while a request runs.
Keep one selection per detail pane and clear it when the request changes.
Trame owns interval input. Wren knows the order of the rows and which rows have measurements.
