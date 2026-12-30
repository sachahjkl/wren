# Windows Media Foundation interfaces

Media Foundation passes the address of the COM interface as the first argument of each vtable call.
An inherited slot keeps the receiver type declared by its base interface.

Embed each base interface at offset zero in the derived interface's raw union. Use `using #as` on
the base field so Formula can project the derived pointer to the type of the inherited slot.
Keep the vtable prefix in SDK order and declare each inherited slot once. A plain `using` on
the vtable exposes slot names; the vtable pointer is never the receiver.

Exercise the binding with in-memory vtables. Check that inherited calls receive the original
interface address, including a call that projects through both `IMFAttributes` and `IUnknown`.
