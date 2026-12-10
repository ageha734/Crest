const makeBridge = () => {
  let current = null;
  const excluded = "script,style,noscript,template,input,textarea,select,option,code,pre,kbd,samp," +
    "svg,canvas,iframe,object,embed,[contenteditable],[role='textbox'],[translate='no'],.notranslate,[hidden]";
  const isVisibleText = (node, parent) => {
    if (parent.checkVisibility({checkVisibilityCSS:true,checkOpacity:true})) return true;
    const style = getComputedStyle(parent);
    if (style.display !== "contents" || style.visibility !== "visible" || Number(style.opacity) === 0) return false;
    let ancestor = parent.parentElement;
    while (ancestor) {
      if (ancestor.checkVisibility({checkVisibilityCSS:true,checkOpacity:true})) {
        const range = document.createRange();
        range.selectNode(node);
        return range.getClientRects().length > 0;
      }
      const ancestorStyle = getComputedStyle(ancestor);
      if (ancestorStyle.display !== "contents" || ancestorStyle.visibility !== "visible"
          || Number(ancestorStyle.opacity) === 0) {
        return false;
      }
      ancestor = ancestor.parentElement;
    }
    return false;
  };
  const eligible = node => {
    const parent = node.parentElement;
    return node.isConnected && parent && !parent.isContentEditable && parent.translate !== false &&
      !parent.closest(excluded) && isVisibleText(node, parent);
  };
  const route = () => location.href.split("#")[0];
  const walker = () => document.body && document.contentType === "text/html"
    ? document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT) : null;
  const sample = () => {
    const tree = walker();
    if (!tree) return {text:"",language:""};
    const start = performance.now();
    let node, count = 0, value = "";
    while ((node = tree.nextNode()) && count++ < 400 && value.length < 3000 && performance.now() - start < 8) {
      if (node.data.trim() && eligible(node)) value += " " + node.data.trim();
    }
    return {text:value.slice(0, 3000), language:document.documentElement.lang.trim()};
  };
  const queue = (state, node) => {
    if ((node.nodeType === Node.TEXT_NODE || node.nodeType === Node.ELEMENT_NODE) && state.pending.size < 2000) {
      state.pending.add(node);
    }
  };
  const wake = (state, changed) => {
    state.waiter?.resolve(changed);
    state.waiter = null;
  };
  const disown = (state, entry) => {
    entry.disowned = true;
    if (state.byNode.get(entry.node) === entry) state.byNode.delete(entry.node);
    if (entry.reference) {
      state.journal.delete(entry.reference);
      state.collected.unregister(entry);
    }
  };
  const recordChanges = records => {
    if (!current) return;
    for (const mutation of records) {
      if (mutation.type === "characterData") {
        const entry = current.byNode.get(mutation.target);
        if (entry) disown(current, entry);
        queue(current, mutation.target);
      } else if (mutation.type === "attributes") {
        queue(current, mutation.target);
      } else {
        for (const node of mutation.addedNodes) queue(current, node);
      }
    }
    if (current.pending.size) wake(current, true);
  };
  const observe = state => state.observer.observe(document.documentElement, {
    subtree:true, characterData:true, childList:true, attributeFilter:["hidden","open"]
  });
  const restore = id => {
    if (!current || current.id !== id) return false;
    const state = current;
    recordChanges(state.observer.takeRecords());
    state.observer.disconnect();
    current = null;
    wake(state, false);
    for (const reference of state.journal) {
      const entry = reference.deref();
      if (entry && entry.node.data === entry.translated) {
        entry.node.data = entry.original;
      }
    }
    return true;
  };
  const capture = async id => {
    if (current) restore(current.id);
    if (!document.body || document.contentType !== "text/html") return {texts:[],limited:false};
    // The node owns its original through the weak map. The journal lets Show Original
    // find live entries without keeping detached rows from an infinite feed alive.
    const journal = new Set();
    const state = {id, route:route(), byNode:new WeakMap(), pending:new Set(), journal,
      collected:new FinalizationRegistry(reference => journal.delete(reference)),
      batch:[], batchID:null, waiter:null, observer:new MutationObserver(recordChanges)};
    current = state;
    observe(state);
    const limited = await collect(state, [document.body], state.batch);
    if (current !== state || state.route !== route()) return {texts:[],limited:false};
    return {texts:state.batch.map(e => e.original.trim()), limited};
  };
  // A hidden tab can lose its translation session between capturing and applying a batch.
  // Return its unfinished nodes to the queue before another session takes over.
  const stopWaiting = (id, watcher) => {
    if (!current || current.id !== id) return;
    if (current.waiter?.watcher === watcher) wake(current, false);
    if (current.batchID !== watcher) return;
    for (const root of current.scanning ?? []) queue(current, root);
    current.scanning = null;
    for (const entry of current.batch) {
      if (entry.translated === null) {
        disown(current, entry);
        queue(current, entry.node);
      }
    }
    current.batch = [];
    current.batchID = null;
  };
  const waitForChanges = (id, watcher) => {
    if (!current || current.id !== id || current.route !== route()) return false;
    if (current.waiter) wake(current, false);
    if (current.batchID !== null && current.batchID !== watcher) stopWaiting(id, current.batchID);
    if (current.pending.size) return true;
    return new Promise(resolve => { current.waiter = {watcher, resolve}; });
  };
  const captureChanges = async (id, watcher) => {
    const state = current;
    if (!state || state.id !== id || state.route !== route()) return [];
    recordChanges(state.observer.takeRecords());
    const roots = state.pending;
    state.pending = new Set();
    const batch = [];
    state.batch = batch;
    state.batchID = watcher;
    state.scanning = roots;
    await collect(state, roots, batch);
    if (current !== state || state.batch !== batch || state.route !== route()) return [];
    state.scanning = null;
    return batch.map(entry => entry.original.trim());
  };
  // Initial and later batches share the same exclusions, work limits and restoration journal.
  const collect = async (state, roots, batch) => {
    let visited = 0, characters = 0, limited = false, sliceStart = performance.now();
    for (const root of roots) {
      if (!document.body?.contains(root)) continue;
      const tree = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
      let node = root.nodeType === Node.TEXT_NODE ? root : tree.nextNode();
      while (node) {
        if (++visited > 30000 || batch.length >= 2000 || characters >= 120000) return true;
        const previous = state.byNode.get(node);
        // A virtual list may reuse a detached text node, outside the observer's subtree.
        if (previous && node.data !== (previous.translated ?? previous.original)) disown(state, previous);
        const text = node.data.trim();
        if (!state.byNode.has(node) && text && eligible(node)) {
          if (text.length > 5000) {
            limited = true;
          } else {
            const entry = {node, original:node.data, translated:null, disowned:false};
            state.byNode.set(node, entry);
            batch.push(entry);
            characters += text.length;
          }
        }
        if (performance.now() - sliceStart >= 8) {
          await new Promise(resolve => setTimeout(resolve, 0));
          if (current !== state || state.route !== route() || state.batch !== batch) {
            return limited;
          }
          sliceStart = performance.now();
        }
        node = tree.nextNode();
      }
    }
    return limited;
  };
  const apply = (id, values, start, indices, watcher) => {
    if (!current || current.id !== id || current.route !== route()) return 0;
    const state = current;
    if ((watcher || null) !== state.batchID) return 0;
    recordChanges(state.observer.takeRecords());
    state.observer.disconnect();
    let count = 0;
    values.forEach((value, i) => {
      const entry = state.batch[indices[i] ?? start + i];
      if (!entry || entry.disowned || !eligible(entry.node) || entry.node.data !== entry.original || typeof value !== "string") return;
      const leading = entry.original.match(/^\s*/)[0];
      const trailing = entry.original.match(/\s*$/)[0];
      entry.translated = leading + value.trim() + trailing;
      entry.node.data = entry.translated;
      if (!entry.reference) {
        entry.reference = new WeakRef(entry);
        state.journal.add(entry.reference);
        state.collected.register(entry, entry.reference, entry);
      }
      count++;
    });
    observe(state);
    return count;
  };
  // Restore before WebKit freezes a document in its back/forward cache.
  window.addEventListener("pagehide", () => { if (current) restore(current.id); });
  return {sample,capture,waitForChanges,captureChanges,stopWaiting,apply,restore};
};
const bridge = window.__crestPageTranslation ??= makeBridge();
if (action === "sample") return bridge.sample();
if (action === "capture") return await bridge.capture(token);
if (action === "waitForChanges") return await bridge.waitForChanges(token, watcher);
if (action === "captureChanges") return await bridge.captureChanges(token, watcher);
if (action === "stopWaiting") { bridge.stopWaiting(token, watcher); return null; }
if (action === "apply") return bridge.apply(token,texts,offset,indices,typeof watcher === "string" ? watcher : "");
if (action === "restore") return bridge.restore(token);
return null;
