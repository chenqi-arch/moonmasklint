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
// Capture the canonical directory and its filesystem identity once per batch.
extern "js" fn node_root(
  input : String,
  directory : Bool,
) -> FixedArray[String] =
  #| (input, directory) => {
  #|   const fs = globalThis.process.getBuiltinModule("node:fs");
  #|   const path = globalThis.process.getBuiltinModule("node:path");
  #|   try {
  #|     const folder = fs.realpathSync.native(directory ? input : path.dirname(input));
  #|     const stat = fs.lstatSync(folder, {bigint: true});
  #|     return stat.isDirectory() ? [folder, String(stat.dev), String(stat.ino)] : [];
  #|   } catch {
  #|     return [];
  #|   }
  #| }

///|
// Result is [one status byte, payload]. An empty root reads the explicitly
// selected manifest. A captured root scopes reads of manifest entries.
extern "js" fn node_read(
  input : String,
  root : FixedArray[String],
  limit : Int32,
) -> FixedArray[Bytes] =
  #| (input, root, limit) => {
  #|   const fs = globalThis.process.getBuiltinModule("node:fs");
  #|   const path = globalThis.process.getBuiltinModule("node:path");
  #|   const error = code => [Uint8Array.of(code), new Uint8Array()];
  #|   const scoped = root.length !== 0;
  #|   const metadata = {bigint: true};
  #|   const directoryPrefix = scoped && !root[0].endsWith(path.sep) ? root[0] + path.sep : root[0];
  #|   // These paths are canonical. Keep their case when testing containment.
  #|   const inside = file => file !== root[0] && file.startsWith(directoryPrefix);
  #|   const sameFile = (left, right) =>
  #|     left.isFile() && right.isFile() && left.ino !== 0n &&
  #|     left.dev === right.dev && left.ino === right.ino;
  #|   let handle;
  #|   try {
  #|     const candidate = scoped ? path.resolve(root[0], input) : input;
  #|     const source = scoped ? fs.realpathSync.native(candidate) : candidate;
  #|     if (scoped && !inside(source)) return error(3);
  #|     const before = scoped ? fs.lstatSync(source, metadata) : null;
  #|     if (before && !before.isFile()) return error(1);
  #|     const flags = fs.constants.O_RDONLY | (fs.constants.O_NONBLOCK ?? 0) |
  #|       (scoped ? (fs.constants.O_NOFOLLOW ?? 0) : 0);
  #|     handle = fs.openSync(source, flags);
  #|     const stat = fs.fstatSync(handle, metadata);
  #|     if (!stat.isFile()) return error(1);
  #|     if (scoped) {
  #|       const current = fs.realpathSync.native(candidate);
  #|       if (!inside(current)) return error(3);
  #|       const directory = fs.lstatSync(root[0], metadata);
  #|       if (!directory.isDirectory() || directory.ino === 0n ||
  #|           String(directory.dev) !== root[1] || String(directory.ino) !== root[2] ||
  #|           current !== source || !sameFile(before, stat) ||
  #|           !sameFile(stat, fs.lstatSync(current, metadata))) return error(4);
  #|       if (globalThis.process.platform === "linux" && fs.existsSync("/proc/self/fd")) {
  #|         const opened = fs.readlinkSync("/proc/self/fd/" + handle);
  #|         if (!inside(opened)) return error(3);
  #|         if (opened !== source) return error(4);
  #|       }
  #|     }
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
  #|     if (scoped) {
  #|       const after = fs.fstatSync(handle, metadata);
  #|       if (stat.size !== after.size || stat.mtimeNs !== after.mtimeNs ||
  #|           stat.ctimeNs !== after.ctimeNs) return error(4);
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

///|
// Enumerate only regular input files. Abort on ambiguous names or links
// instead of silently reporting a partial dataset as complete.
extern "js" fn list_files(
  root : String,
  masks : Bool,
  limit : Int32,
) -> FixedArray[String] =
  #| (root, masks, limit) => {
  #|   const fs = process.getBuiltinModule("node:fs");
  #|   const path = process.getBuiltinModule("node:path");
  #|   const files = [""];
  #|   const stack = [""];
  #|   let visited = 0;
  #|   try {
  #|     while (stack.length) {
  #|       const prefix = stack.pop();
  #|       const current = path.join(root, prefix);
  #|       if (fs.realpathSync.native(current) !== current) return ["UNSTABLE_DIRECTORY"];
  #|       const dir = fs.opendirSync(current);
  #|       try {
  #|         for (let entry; (entry = dir.readSync()) !== null;) {
  #|           if (++visited > limit * 8) return ["DIRECTORY_LIMIT"];
  #|           const name = entry.name;
  #|           const relative = prefix ? prefix + "/" + name : name;
  #|           if (relative.length > 512 || name.includes("\\") || name.includes("\ufffd"))
  #|             return ["BAD_PATH"];
  #|           if (entry.isSymbolicLink()) return ["LINK_IN_DATASET"];
  #|           if (entry.isDirectory()) stack.push(relative);
  #|           else if (entry.isFile() && (/\.(bmp|gif|webp|tiff?)$/i.test(name) ||
  #|                    (masks && /\.jpe?g$/i.test(name)))) return ["UNSUPPORTED_IMAGE_FILE"];
  #|           else if (entry.isFile() && (masks ? /\.png$/i : /\.(jpe?g|png)$/i).test(name)) {
  #|             if (files.length > limit) return ["TOO_MANY_SAMPLES"];
  #|             files.push(relative);
  #|           }
  #|         }
  #|       } finally { dir.closeSync(); }
  #|     }
  #|     return files;
  #|   } catch { return ["DIRECTORY_READ_FAILED"]; }
  #| }

///|
extern "js" fn file_digest(bytes : Bytes) -> String =
  #| bytes => process.getBuiltinModule("node:crypto").createHash("sha256").update(bytes).digest("hex")

///|
extern "js" fn roots_overlap(a : String, b : String) -> Bool =
  #| (a, b) => {
  #|   const path = process.getBuiltinModule("node:path");
  #|   const contains = (parent, child) => {
  #|     const rel = path.relative(parent, child);
  #|     return !path.isAbsolute(rel) && rel !== ".." && !rel.startsWith(".." + path.sep);
  #|   };
  #|   return contains(a,b) || contains(b,a);
  #| }
