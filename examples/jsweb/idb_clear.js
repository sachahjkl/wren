// The clear closes the open connection and aborts a blocked upgrade before the database can be opened again.

test("clear site data", async () => {
  const db = await new Promise((resolve, reject) => {
    const r = indexedDB.open("to_clear", 3);
    r.onupgradeneeded = () => r.result.createObjectStore("s").put("value", "k");
    r.onsuccess = () => resolve(r.result);
    r.onerror = () => reject(r.error);
  });
  ok((await indexedDB.databases()).some((d) => d.name === "to_clear"), "the database is listed");
  const fixture = "clear-site-data";
  await caches.open(fixture);
  const root = await navigator.storage.getDirectory();
  await root.getFileHandle(fixture, {create: true});
  const closed = new Promise((resolve) => { db.onclose = resolve; });
  const upgrade = indexedDB.open("to_clear", db.version + 1);
  const blocked = new Promise((resolve) => { upgrade.onblocked = resolve; });
  const cancelled = new Promise((resolve) => {
    upgrade.onerror = () => resolve(upgrade.error.name);
    upgrade.onsuccess = () => {
      upgrade.result.close();
      resolve("success");
    };
  });
  await blocked;
  eq(await signal("clear"), true, "the journal was cleared");
  eq((await closed).type, "close", "the connection heard close");
  eq(await cancelled, "AbortError", "the blocked upgrade was cancelled");
  eq(await caches.has(fixture), false, "the cache was cleared");
  await rejects(root.getFileHandle(fixture), "NotFoundError", "the origin private file was cleared");
  throws(() => db.transaction("s"), "InvalidStateError", "no transaction on it");
  eq((await indexedDB.databases()).length, 0, "no database left");
  const db2 = await new Promise((resolve, reject) => {
    const r = indexedDB.open("to_clear");
    r.onupgradeneeded = () => {};
    r.onsuccess = () => resolve(r.result);
    r.onerror = () => reject(r.error);
  });
  eq(db2.version, 1, "a new database at version 1");
  eq(db2.objectStoreNames.length, 0, "without stores");
  db2.close();
});

__run();
