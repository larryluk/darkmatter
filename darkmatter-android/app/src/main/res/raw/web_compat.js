/*
 * 暗物质 WebView 兼容垫片（document-start 注入，早于任何页面脚本执行）
 *
 * 为什么在这里：部分设备系统 WebView 内核偏旧（实测华为平板 SCM-W09 为 Chromium 114），
 * 新一代网页服务在引导阶段就会调用 Chrome 116+ / 119+ 才有的 API，抛未捕获的 TypeError
 * 后直接停在加载态或白屏。本文件只补「缺了就会崩、语义可精确还原」的 API，全部幂等，
 * 不修改 DOM、不改 UA、不污染全局状态。
 *
 * 维护约定：每个补丁必须带特性检测；只补标准语义可等价实现的 API；不做站点特定逻辑。
 * 新增补丁后，请在真机（老内核 + 新内核）各验证一次。
 */
(function () {
  var g = typeof globalThis !== "undefined" ? globalThis : window;

  /* ---------- Promise ---------- */
  if (typeof Promise.withResolvers !== "function") {
    // Chrome 119
    Promise.withResolvers = function () {
      var resolve, reject;
      var promise = new Promise(function (res, rej) { resolve = res; reject = rej; });
      return { promise: promise, resolve: resolve, reject: reject };
    };
  }
  if (typeof Promise.try !== "function") {
    // Chrome 128
    Promise.try = function (fn) {
      var args = Array.prototype.slice.call(arguments, 1);
      return new Promise(function (resolve) { resolve(fn.apply(undefined, args)); });
    };
  }

  /* ---------- AbortSignal ---------- */
  if (typeof AbortSignal.any !== "function") {
    // Chrome 116
    AbortSignal.any = function (signals) {
      var controller = new AbortController();
      var list = Array.prototype.slice.call(signals);
      for (var i = 0; i < list.length; i++) {
        if (list[i].aborted) { controller.abort(list[i].reason); return controller.signal; }
      }
      list.forEach(function (signal) {
        signal.addEventListener("abort", function () { controller.abort(signal.reason); }, { once: true });
      });
      return controller.signal;
    };
  }
  if (typeof AbortSignal.timeout !== "function") {
    // Chrome 103
    AbortSignal.timeout = function (ms) {
      var controller = new AbortController();
      setTimeout(function () {
        try { controller.abort(new DOMException("signal timed out", "TimeoutError")); }
        catch (e) { controller.abort(); }
      }, ms);
      return controller.signal;
    };
  }

  /* ---------- Object / Map groupBy ---------- */
  if (typeof Object.groupBy !== "function") {
    // Chrome 117
    Object.groupBy = function (items, callback) {
      var out = Object.create(null);
      var arr = Array.from(items);
      for (var i = 0; i < arr.length; i++) {
        var key = callback(arr[i], i);
        key = typeof key === "symbol" ? key : String(key);
        if (!out[key]) out[key] = [];
        out[key].push(arr[i]);
      }
      return out;
    };
  }
  if (typeof Map.groupBy !== "function") {
    // Chrome 117
    Map.groupBy = function (items, callback) {
      var out = new Map();
      var arr = Array.from(items);
      for (var i = 0; i < arr.length; i++) {
        var key = callback(arr[i], i);
        var list = out.get(key);
        if (!list) { list = []; out.set(key, list); }
        list.push(arr[i]);
      }
      return out;
    };
  }

  /* ---------- Array 非破坏性方法（Chrome 110） ---------- */
  if (typeof Array.prototype.toSorted !== "function") {
    Array.prototype.toSorted = function (compareFn) {
      return Array.prototype.slice.call(this).sort(compareFn);
    };
  }
  if (typeof Array.prototype.toReversed !== "function") {
    Array.prototype.toReversed = function () {
      return Array.prototype.slice.call(this).reverse();
    };
  }
  if (typeof Array.prototype.toSpliced !== "function") {
    Array.prototype.toSpliced = function (start, deleteCount) {
      var copy = Array.prototype.slice.call(this);
      var rest = Array.prototype.slice.call(arguments, 2);
      var args = arguments.length <= 1 ? [start] : [start, deleteCount].concat(rest);
      copy.splice.apply(copy, args);
      return copy;
    };
  }
  if (typeof Array.prototype.with !== "function") {
    Array.prototype.with = function (index, value) {
      var copy = Array.prototype.slice.call(this);
      var i = index < 0 ? copy.length + index : index;
      copy[i] = value;
      return copy;
    };
  }
  if (typeof Array.fromAsync !== "function") {
    // Chrome 121
    Array.fromAsync = function (items, mapFn, thisArg) {
      return new Promise(function (resolve, reject) {
        var out = [];
        var index = 0;
        var iterable = items != null && typeof items[Symbol.asyncIterator] === "function"
          ? items[Symbol.asyncIterator]()
          : items[Symbol.iterator]();
        function step() {
          var next;
          try { next = iterable.next(); } catch (e) { reject(e); return; }
          Promise.resolve(next).then(function (res) {
            if (res.done) { resolve(out); return; }
            var value = res.value;
            Promise.resolve(mapFn ? mapFn.call(thisArg, value, index++) : value).then(function (v) {
              out.push(v);
              step();
            }, reject);
          }, reject);
        }
        step();
      });
    };
  }

  /* ---------- Set 集合运算（Chrome 122） ---------- */
  if (typeof Set.prototype.union !== "function") {
    Set.prototype.union = function (other) {
      var out = new Set(this);
      other.forEach(function (v) { out.add(v); });
      return out;
    };
    Set.prototype.intersection = function (other) {
      var out = new Set();
      this.forEach(function (v) { if (other.has(v)) out.add(v); });
      return out;
    };
    Set.prototype.difference = function (other) {
      var out = new Set();
      this.forEach(function (v) { if (!other.has(v)) out.add(v); });
      return out;
    };
    Set.prototype.symmetricDifference = function (other) {
      var out = new Set(this);
      other.forEach(function (v) { if (out.has(v)) out.delete(v); else out.add(v); });
      return out;
    };
    Set.prototype.isSubsetOf = function (other) {
      var ok = true;
      this.forEach(function (v) { if (!other.has(v)) ok = false; });
      return ok;
    };
    Set.prototype.isSupersetOf = function (other) {
      var ok = true;
      other.forEach(function (v) { if (!this.has(v)) ok = false; }, this);
      return ok;
    };
    Set.prototype.isDisjointFrom = function (other) {
      var ok = true;
      this.forEach(function (v) { if (other.has(v)) ok = false; });
      return ok;
    };
  }

  /* ---------- URL ---------- */
  if (typeof URL.canParse !== "function") {
    URL.canParse = function (url, base) {
      try { new URL(url, base); return true; } catch (e) { return false; }
    };
  }
  if (typeof URL.parse !== "function") {
    // Chrome 126
    URL.parse = function (url, base) {
      try { return new URL(url, base); } catch (e) { return null; }
    };
  }

  /* ---------- RegExp.escape（Chrome 136，近似实现：转义元字符） ---------- */
  if (typeof RegExp.escape !== "function") {
    RegExp.escape = function (input) {
      return String(input).replace(/[\\^$.*+?()[\]{}|/]/g, "\\$&");
    };
  }

  /* ---------- Error.isError（Chrome 134） ---------- */
  if (typeof Error.isError !== "function") {
    Error.isError = function (value) {
      return value instanceof Error || Object.prototype.toString.call(value) === "[object Error]";
    };
  }

  /* ---------- Uint8Array base64（Chrome 130） ---------- */
  if (typeof Uint8Array.fromBase64 !== "function") {
    Uint8Array.fromBase64 = function (b64) {
      var bin = atob(b64);
      var out = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i) & 0xff;
      return out;
    };
  }
  if (typeof Uint8Array.prototype.toBase64 !== "function") {
    Uint8Array.prototype.toBase64 = function () {
      var s = "";
      for (var i = 0; i < this.length; i++) s += String.fromCharCode(this[i]);
      return btoa(s);
    };
  }

  /* ---------- Iterator helpers（Chrome 122，同步子集） ---------- */
  (function () {
    var proto = null;
    try {
      proto = (typeof Iterator !== "undefined" && Iterator.prototype)
        ? Iterator.prototype
        : Object.getPrototypeOf(Object.getPrototypeOf([][Symbol.iterator]()));
    } catch (e) { proto = null; }
    if (!proto || typeof proto.map === "function" || typeof Symbol === "undefined") return;

    function iteratorOf(nextFn) {
      var it = { next: nextFn };
      it[Symbol.iterator] = function () { return this; };
      return it;
    }

    proto.map = function (fn, thisArg) {
      var src = this, i = 0;
      return iteratorOf(function () {
        var r = src.next();
        if (r.done) return { value: undefined, done: true };
        return { value: fn.call(thisArg, r.value, i++), done: false };
      });
    };
    proto.filter = function (fn, thisArg) {
      var src = this, i = 0;
      return iteratorOf(function () {
        while (true) {
          var r = src.next();
          if (r.done) return { value: undefined, done: true };
          if (fn.call(thisArg, r.value, i++)) return { value: r.value, done: false };
        }
      });
    };
    proto.take = function (limit) {
      var src = this, left = Math.max(0, Number(limit) || 0);
      return iteratorOf(function () {
        if (left <= 0) return { value: undefined, done: true };
        left--;
        return src.next();
      });
    };
    proto.drop = function (limit) {
      var src = this, left = Math.max(0, Number(limit) || 0);
      return iteratorOf(function () {
        while (left > 0) {
          left--;
          var dropped = src.next();
          if (dropped.done) return dropped;
        }
        return src.next();
      });
    };
    proto.flatMap = function (fn, thisArg) {
      var src = this, i = 0, inner = null;
      return iteratorOf(function () {
        while (true) {
          if (inner) {
            var ir = inner.next();
            if (!ir.done) return { value: ir.value, done: false };
            inner = null;
          }
          var r = src.next();
          if (r.done) return { value: undefined, done: true };
          var mapped = fn.call(thisArg, r.value, i++);
          if (mapped && typeof mapped[Symbol.iterator] === "function") inner = mapped[Symbol.iterator]();
          else return { value: mapped, done: false };
        }
      });
    };
    proto.toArray = function () {
      var out = [];
      var r;
      while (!(r = this.next()).done) out.push(r.value);
      return out;
    };
    proto.forEach = function (fn, thisArg) {
      var i = 0, r;
      while (!(r = this.next()).done) fn.call(thisArg, r.value, i++);
    };
    proto.reduce = function (fn) {
      var hasInit = arguments.length > 1;
      var acc = arguments[1];
      var i = 0, r;
      while (!(r = this.next()).done) {
        if (!hasInit) { acc = r.value; hasInit = true; i++; continue; }
        acc = fn(acc, r.value, i++);
      }
      if (!hasInit) throw new TypeError("Reduce of empty iterator with no initial value");
      return acc;
    };
    proto.some = function (fn, thisArg) {
      var i = 0, r;
      while (!(r = this.next()).done) if (fn.call(thisArg, r.value, i++)) return true;
      return false;
    };
    proto.every = function (fn, thisArg) {
      var i = 0, r;
      while (!(r = this.next()).done) if (!fn.call(thisArg, r.value, i++)) return false;
      return true;
    };
    proto.find = function (fn, thisArg) {
      var i = 0, r;
      while (!(r = this.next()).done) if (fn.call(thisArg, r.value, i++)) return r.value;
      return undefined;
    };
  })();

  /* ---------- window.open ---------- */
  /*
   * App 关闭了 WebView 的多窗口支持（setSupportMultipleWindows(false)），
   * 此时 window.open(url) 直接返回 null 且目标地址不会加载 —— OAuth 弹窗、
   * 「在新标签打开」类链接全部静默失效。这里把 http(s)/相对地址降级为当前窗口跳转；
   * 空地址（先 open 再 document.write 的写法）无法模拟，仍返回 null。
   */
  try {
    var __dmOriginalOpen = window.open;
    window.open = function (url) {
      if (typeof url === "string" && url.length > 0 && url !== "about:blank") {
        try {
          var resolved = new URL(url, document.baseURI).href;
          if (resolved.indexOf("http://") === 0 || resolved.indexOf("https://") === 0) {
            window.location.assign(resolved);
            return window;
          }
        } catch (e) { /* fall through */ }
      }
      try { return __dmOriginalOpen ? __dmOriginalOpen.apply(window, arguments) : null; }
      catch (e2) { return null; }
    };
  } catch (e) { /* ignore */ }
})();
