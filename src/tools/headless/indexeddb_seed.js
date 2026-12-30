// The first two values reach the 2 MiB reply threshold. The third needs another batch.
const LARGE_VALUE_BYTES = 1200000;
const largeText = "x".repeat(LARGE_VALUE_BYTES);
const request = indexedDB.open("persisted", 1);
request.onupgradeneeded = () => {
    const store = request.result.createObjectStore("records");
    store.put({ id: "first", group: "duplicate", text: largeText }, 1);
    store.put({ id: "second", group: "duplicate", text: largeText }, 2);
    store.put({ id: "third", group: "single", text: "small" }, 3);
};
request.onerror = () => { throw request.error; };
request.onsuccess = () => {
    request.result.close();
    seedReadBucket("value-reads", "profile saved");
};

function seedReadBucket(name, signal) {
    navigator.storageBuckets.open(name).then(bucket => {
        const open = bucket.indexedDB.open("saved", 1);
        open.onupgradeneeded = () => {
            open.result.createObjectStore("records").put("old value", 1);
        };
        open.onerror = () => { throw open.error; };
        open.onsuccess = () => {
            open.result.close();
            console.log(signal);
        };
    });
}
