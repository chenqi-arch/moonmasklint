// Inject an inconsistent identity and a changed revision for synthetic files.
// The identity mismatch must be reported before requesting any pixel bytes.
const fs = require("node:fs");
const path = require("node:path");

const { openSync, fstatSync, readSync, closeSync } = fs;
let selectedFd;
let observedFd;
let statChecks = 0;
fs.openSync = (file, ...options) => {
  const fd = openSync(file, ...options);
  if (typeof file === "string" && path.basename(file) === "identity.png") {
    selectedFd = fd;
  }
  if (typeof file === "string" && path.basename(file) === "revision.png") {
    observedFd = fd;
    statChecks = 0;
  }
  return fd;
};
fs.fstatSync = (fd, ...options) => {
  const stat = fstatSync(fd, ...options);
  if (fd === selectedFd) stat.ino += typeof stat.ino === "bigint" ? 1n : 1;
  if (fd === observedFd && statChecks++ > 0) stat.mtimeNs += 1n;
  return stat;
};
fs.readSync = (fd, ...options) => {
  if (fd === selectedFd) throw new Error("Read requested for an unverified identity");
  return readSync(fd, ...options);
};
fs.closeSync = fd => {
  closeSync(fd);
  if (fd === selectedFd) selectedFd = undefined;
  if (fd === observedFd) observedFd = undefined;
};
