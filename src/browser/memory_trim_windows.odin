package browser

// Giving memory back on Windows (memory_trim.odin has the neutral part): compacts the process heaps' free blocks
// (HeapCompact). Direct3D 12 and Vulkan drivers manage their own pools. memory_trim_other.odin is the Linux counterpart.

import "core:sys/windows"

foreign import kernel32_trim "system:Kernel32.lib"

@(default_calling_convention = "system", private = "file")
foreign kernel32_trim {
	@(link_name = "GetProcessHeaps") trim_GetProcessHeaps :: proc(n: u32, heaps: [^]windows.HANDLE) -> u32 ---
	@(link_name = "HeapCompact") trim_HeapCompact :: proc(heap: windows.HANDLE, flags: u32) -> uint ---
}

memory_trim_native :: proc(app: ^App) {
	heaps: [64]windows.HANDLE
	n := min(int(trim_GetProcessHeaps(len(heaps), &heaps[0])), len(heaps))
	for i in 0 ..< n { trim_HeapCompact(heaps[i], 0) }
}
