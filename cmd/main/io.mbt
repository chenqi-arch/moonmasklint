///|
extern "js" fn node_args() -> FixedArray[String] =
  #| () => globalThis.process.argv.slice(2)

///|
extern "js" fn node_stderr(text : String) -> Unit =
  #| (text) => { globalThis.process.stderr.write(text + "\n"); }

///|
extern "js" fn node_exit(code : Int32) -> Unit =
  #| (code) => { globalThis.process.exitCode = code; }

///|
// Result is [one status byte, payload]. An empty relative path reads the
// manifest itself. A nonempty relative path is resolved under its directory.
extern "js" fn node_read(
  manifest : String,
  relative : String,
  limit : Int32,
) -> FixedArray[Bytes] =
  #| (manifest, relative, limit) => {
  #|   const fs = globalThis.process.getBuiltinModule("node:fs");
  #|   const path = globalThis.process.getBuiltinModule("node:path");
  #|   const error = code => [Uint8Array.of(code), new Uint8Array()];
  #|   let handle;
  #|   try {
  #|     let source = manifest;
  #|     if (relative !== "") {
  #|       const root = fs.realpathSync(path.dirname(manifest));
  #|       source = fs.realpathSync(path.resolve(root, relative));
  #|       const location = path.relative(root, source);
  #|       if (path.isAbsolute(location) || location === ".." ||
  #|           location.startsWith(".." + path.sep)) return error(3);
  #|     }
  #|     const flags = fs.constants.O_RDONLY | (fs.constants.O_NONBLOCK ?? 0);
  #|     handle = fs.openSync(source, flags);
  #|     const stat = fs.fstatSync(handle);
  #|     if (!stat.isFile()) return error(1);
  #|     if (stat.size > limit) return error(2);
  #|     let total = 0;
  #|     const slices = [];
  #|     for (;;) {
  #|       const block = Buffer.allocUnsafe(Math.min(65536, limit + 1 - total));
  #|       const size = fs.readSync(handle, block, 0, block.length, null);
  #|       if (size === 0) break;
  #|       total += size;
  #|       if (total > limit) return error(2);
  #|       slices.push(block.subarray(0, size));
  #|     }
  #|     return [Uint8Array.of(0), Buffer.concat(slices, total)];
  #|   } catch {
  #|     return error(1);
  #|   } finally {
  #|     if (handle !== undefined) {
  #|       try { fs.closeSync(handle); } catch {}
  #|     }
  #|   }
  #| }

///|
extern "js" fn decode_utf8(data : Bytes) -> String =
  #| (data) => {
  #|   try {
  #|     return "+" + new TextDecoder("utf-8", {fatal: true, ignoreBOM: true}).decode(data);
  #|   } catch {
  #|     return "";
  #|   }
  #| }
