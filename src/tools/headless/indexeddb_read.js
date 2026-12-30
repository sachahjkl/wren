function check(condition, message) {
    if (!condition) throw new Error(message);
}

let db;
let abandoned;
let abortErrors = 0;
const openIndex = indexedDB.open("persisted", 2);
openIndex.onupgradeneeded = () => {
    openIndex.transaction.objectStore("records").createIndex("byId", "id", { unique: true });
};
openIndex.onerror = () => { throw openIndex.error; };
openIndex.onsuccess = () => {
    db = openIndex.result;
    const tx = db.transaction("records");
    const store = tx.objectStore("records");
    const index = store.index("byId");
    const results = [];

    const get = index.get("third");
    check(get.readyState === "pending", "A new read must be pending.");
    get.onsuccess = () => {
        check(get.readyState === "done" && get.result.text === "small", "Read the saved value.");
        results.push("get");
    };

    const key = index.getKey("second");
    key.onsuccess = () => {
        check(key.result === 2, "getKey must return the primary key.");
        results.push("key");
    };

    const list = store.getAll();
    list.onsuccess = () => {
        check(list.result.map(row => row.id).join() === "first,second,third", "Join all list chunks in order.");
        check(list.result[0].text === list.result[1].text && list.result[2].text === "small", "Keep each chunk's value.");
        results.push("list");
    };

    const records = index.getAllRecords({ direction: "prev", count: 2 });
    records.onsuccess = () => {
        check(records.result.map(row => row.key).join() === "third,second", "Respect the index direction and limit.");
        check(records.result[1].primaryKey === 2 && records.result[1].value.id === "second", "Decode the index record.");
        results.push("records");
    };

    const seen = [];
    const cursor = store.openCursor();
    cursor.onsuccess = () => {
        const row = cursor.result;
        if (row) {
            seen.push(row.key + ":" + row.value.id);
            row.continue();
        } else {
            check(seen.join() === "1:first,2:second,3:third", "Visit every cursor position once.");
            results.push("cursor");
        }
    };
    tx.onabort = () => { throw tx.error; };
    tx.oncomplete = () => {
        check(results.join() === "get,key,list,records,cursor", "The transaction must finish after all requests in order.");
        console.log("reads complete");
    };
};

function startCanceledRead() {
    abandoned = db.transaction("records");
    const request = abandoned.objectStore("records").getAll();
    request.onsuccess = () => { throw new Error("An abandoned read succeeded."); };
    request.onerror = () => {
        check(request.error.name === "AbortError", "An abandoned read must fail with AbortError.");
        abortErrors++;
    };
    abandoned.oncomplete = () => { throw new Error("An aborted transaction completed."); };
    abandoned.onabort = () => {
        check(abortErrors === 1, "The request must report its abort before the transaction.");
        console.log("read aborted");
    };
}

function abortRead() {
    abandoned.abort();
}

function checkRollback() {
    db.close();
    let upgradeError;
    const rejected = indexedDB.open("persisted", 3);
    rejected.onupgradeneeded = () => {
        rejected.result.createObjectStore("rolledBack");
        const tx = rejected.transaction;
        tx.objectStore("records").createIndex("conflict", "group", { unique: true });
        tx.onabort = () => { upgradeError = tx.error.name; };
        tx.oncomplete = () => { throw new Error("The conflicting upgrade completed."); };
    };
    rejected.onsuccess = () => { throw new Error("The conflicting index was committed."); };
    rejected.onerror = () => {
        check(rejected.error.name === "AbortError" && upgradeError === "ConstraintError", "Report the index constraint and abort the open.");
        const preserved = indexedDB.open("persisted");
        preserved.onerror = () => { throw preserved.error; };
        preserved.onsuccess = () => {
            const previous = preserved.result;
            check(previous.version === 2 && !previous.objectStoreNames.contains("rolledBack"), "Keep the previous version and store list.");
            const tx = previous.transaction("records");
            const store = tx.objectStore("records");
            check(store.indexNames.contains("byId") && !store.indexNames.contains("conflict"), "Keep the previous index list.");
            const value = store.index("byId").get("first");
            value.onsuccess = () => { check(value.result.id === "first", "Read through the preserved index."); };
            tx.onabort = () => { throw tx.error; };
            tx.oncomplete = () => {
                previous.close();
                check(abortErrors === 1, "A late read result must not settle an abandoned request again.");
                console.log("rollback verified");
            };
        };
    };
}

function startRefusedRead() {
    const tx = db.transaction("records");
    const request = tx.objectStore("records").get(1);
    let errors = 0;
    request.onsuccess = () => { throw new Error("A refused read succeeded."); };
    request.onerror = () => {
        check(request.error.name === "UnknownError", "A refused read must report an I/O error.");
        errors++;
    };
    tx.oncomplete = () => { throw new Error("The refused transaction completed."); };
    tx.onabort = () => {
        check(errors === 1 && tx.error.name === "UnknownError", "The refused read must settle before the transaction aborts.");
        console.log("refused read aborted");
    };
}

const readBucketName = "value-reads";
let bucketEvents = [];
let bucketConnection;

function prepareBucketRead(signal = "bucket read ready") {
    bucketEvents = [];
    navigator.storageBuckets.open(readBucketName).then(bucket => {
        const open = bucket.indexedDB.open("saved");
        open.onerror = () => { throw open.error; };
        open.onupgradeneeded = () => { throw new Error("The saved bucket is missing."); };
        open.onsuccess = () => {
            bucketConnection = open.result;
            // Load the store's keys first so the gate holds the value read.
            const tx = bucketConnection.transaction("records");
            const request = tx.objectStore("records").getKey(1);
            request.onsuccess = () => { check(request.result === 1, "The bucket must contain the saved key."); };
            request.onerror = () => { throw request.error; };
            tx.onabort = () => { throw tx.error; };
            tx.oncomplete = () => { console.log(signal); };
        };
    });
}

function startBucketRead() {
    bucketConnection.onclose = () => {
        bucketEvents.push("close");
        check(bucketEvents.join() === "error,abort,close", "The bucket connection must close once after the read aborts.");
        console.log("old bucket closed");
    };
    const tx = bucketConnection.transaction("records");
    const request = tx.objectStore("records").get(1);
    request.onsuccess = () => { throw new Error("A read from a deleted bucket succeeded."); };
    request.onerror = () => {
        check(request.error.name === "AbortError", "A read from a deleted bucket must report AbortError.");
        bucketEvents.push("error");
    };
    tx.onabort = () => { bucketEvents.push("abort"); };
    tx.oncomplete = () => { throw new Error("A transaction from a deleted bucket completed."); };
}

function deleteReadBucket() {
    navigator.storageBuckets.delete(readBucketName).then(() => {
        check(bucketEvents.join() === "error,abort,close", "Deletion must preserve the old bucket's notifications.");
        console.log("bucket deleted");
    });
}

function recreateReadBucket() {
    navigator.storageBuckets.open(readBucketName).then(bucket => {
        const open = bucket.indexedDB.open("saved");
        open.onerror = () => { throw open.error; };
        open.onupgradeneeded = event => {
            check(event.oldVersion === 0, "A recreated bucket must be empty.");
            open.result.createObjectStore("records").put("new value", 1);
        };
        open.onsuccess = () => {
            const connection = open.result;
            connection.onclose = () => { throw new Error("A late event closed the new bucket connection."); };
            const tx = connection.transaction("records");
            const request = tx.objectStore("records").get(1);
            request.onsuccess = () => { check(request.result === "new value", "Read only the new bucket's value."); };
            request.onerror = () => { throw request.error; };
            tx.onabort = () => { throw tx.error; };
            tx.oncomplete = () => {
                connection.close();
                check(bucketEvents.length === 0 || bucketEvents.join() === "error,abort,close", "No late bucket notification can reach a realm.");
                console.log("bucket recreated");
            };
        };
    });
}
