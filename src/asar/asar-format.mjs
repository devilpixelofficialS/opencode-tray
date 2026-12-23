// Minimal Electron ASAR reader/writer (Node.js built-ins only).
//
// Archive layout (asar v4, Electron's default):
//   [0..8)              outer pickle header: uint32(4), uint32(headerBufSize)
//   [8..8+headerBuf)    inner pickle: uint32(payloadSize), uint32(jsonLen), json, zero padding
//   [8+headerBuf..EOF)  concatenated file data; every file entry has an "offset"
//                       (decimal string) relative to this data start.
//
// All file offsets are strings in the header JSON and must remain so: Electron's
// asar reader and @electron/asar both validate `typeof offset === "string"`.

import fs from 'node:fs';
import crypto from 'node:crypto';

export const INTEGRITY_ALGORITHM = 'SHA256';
export const INTEGRITY_BLOCK_SIZE = 4 * 1024 * 1024;

export function align4(value) {
  return (value + 3) & ~3;
}

/** Compute the same integrity record @electron/asar writes into headers. */
export function computeIntegrity(data) {
  const buffer = Buffer.isBuffer(data) ? data : Buffer.from(data);
  const hash = crypto.createHash(INTEGRITY_ALGORITHM).update(buffer).digest('hex');
  const blocks = [];
  for (let offset = 0; offset < buffer.length; offset += INTEGRITY_BLOCK_SIZE) {
    const end = Math.min(offset + INTEGRITY_BLOCK_SIZE, buffer.length);
    blocks.push(crypto.createHash(INTEGRITY_ALGORITHM).update(buffer.subarray(offset, end)).digest('hex'));
  }
  if (buffer.length === 0) {
    blocks.push(crypto.createHash(INTEGRITY_ALGORITHM).update(buffer).digest('hex'));
  }
  return { algorithm: INTEGRITY_ALGORITHM, hash, blockSize: INTEGRITY_BLOCK_SIZE, blocks };
}

export function sha256File(filePath) {
  const hash = crypto.createHash('sha256');
  const fd = fs.openSync(filePath, 'r');
  try {
    const buffer = Buffer.allocUnsafe(1024 * 1024);
    let bytesRead;
    while ((bytesRead = fs.readSync(fd, buffer, 0, buffer.length, null)) > 0) {
      hash.update(buffer.subarray(0, bytesRead));
    }
  } finally {
    fs.closeSync(fd);
  }
  return hash.digest('hex');
}

export function sha256Text(text) {
  return crypto.createHash('sha256').update(text, 'utf8').digest('hex');
}

/** Read and parse the header of an asar archive. */
export function readHeader(asarPath) {
  const fd = fs.openSync(asarPath, 'r');
  try {
    const stat = fs.fstatSync(fd);
    if (stat.size < 16) throw new Error(`Not an asar archive (too small): ${asarPath}`);

    const sizeBuf = Buffer.alloc(8);
    if (fs.readSync(fd, sizeBuf, 0, 8, 0) !== 8) throw new Error(`Unable to read asar size header: ${asarPath}`);
    const sizePicklePayload = sizeBuf.readUInt32LE(0);
    const headerBufSize = sizeBuf.readUInt32LE(4);
    if (sizePicklePayload !== 4 || headerBufSize < 8 || headerBufSize > stat.size - 8) {
      throw new Error(`Invalid asar header size (${headerBufSize}) in ${asarPath}`);
    }

    const headerBuf = Buffer.alloc(headerBufSize);
    if (fs.readSync(fd, headerBuf, 0, headerBufSize, 8) !== headerBufSize) {
      throw new Error(`Unable to read asar header: ${asarPath}`);
    }
    const payloadSize = headerBuf.readUInt32LE(0);
    const jsonLen = headerBuf.readUInt32LE(4);
    if (payloadSize !== headerBufSize - 4 || jsonLen > payloadSize - 4) {
      throw new Error(`Invalid asar pickle sizes in ${asarPath}`);
    }
    const json = headerBuf.toString('utf8', 8, 8 + jsonLen);
    let header;
    try {
      header = JSON.parse(json);
    } catch (error) {
      throw new Error(`Invalid asar header JSON in ${asarPath}: ${error.message}`);
    }
    if (!header || typeof header !== 'object' || !header.files) {
      throw new Error(`Unsupported asar header (no files map) in ${asarPath}`);
    }
    return {
      archiveSize: stat.size,
      headerBufSize,
      dataStart: 8 + headerBufSize,
      dataLength: stat.size - (8 + headerBufSize),
      header,
      json,
    };
  } finally {
    fs.closeSync(fd);
  }
}

/** Serialize a header object back into the on-disk header bytes. */
export function serializeHeader(header) {
  const json = JSON.stringify(header);
  const jsonLen = Buffer.byteLength(json, 'utf8');
  const padded = align4(jsonLen);
  const payloadSize = 4 + padded;
  const headerBufSize = 4 + payloadSize; // = 8 + padded
  const buffer = Buffer.alloc(8 + headerBufSize);
  buffer.writeUInt32LE(4, 0); // size pickle payload: one uint32 (headerBufSize)
  buffer.writeUInt32LE(headerBufSize, 4);
  buffer.writeUInt32LE(payloadSize, 8);
  buffer.writeUInt32LE(jsonLen, 12);
  buffer.write(json, 16, 'utf8');
  // bytes after json up to padded are zero (Buffer.alloc)
  return { buffer, json, headerBufSize, dataStart: 8 + headerBufSize };
}

/** Resolve a posix-style path ("out/main/index.js") inside a header to its entry. */
export function findEntry(header, posixPath) {
  const parts = posixPath.split('/').filter(Boolean);
  let node = header;
  for (const part of parts) {
    if (!node || typeof node !== 'object' || !node.files || !Object.prototype.hasOwnProperty.call(node.files, part)) {
      return null;
    }
    node = node.files[part];
  }
  return node && typeof node === 'object' ? node : null;
}

/** Find or create the directory node for a posix-style directory path. */
export function ensureDir(header, posixDir) {
  const parts = posixDir.split('/').filter(Boolean);
  let node = header;
  for (const part of parts) {
    if (!node.files[part] || typeof node.files[part] !== 'object') {
      node.files[part] = { files: {} };
    }
    if (!node.files[part].files) {
      throw new Error(`Cannot add files below a non-directory asar entry: ${posixDir}`);
    }
    node = node.files[part];
  }
  return node;
}

/** Delete an entry by posix path. Returns true when something was removed. */
export function deleteEntry(header, posixPath) {
  const parts = posixPath.split('/').filter(Boolean);
  if (parts.length === 0) return false;
  const parent = findEntry(header, parts.slice(0, -1).join('/')) ?? null;
  const parentNode = parts.length === 1 ? header : parent;
  if (!parentNode || !parentNode.files) return false;
  const name = parts[parts.length - 1];
  if (!Object.prototype.hasOwnProperty.call(parentNode.files, name)) return false;
  delete parentNode.files[name];
  return true;
}

/**
 * Read a packed file entry from an open asar archive.
 * `headerInfo` is the return value of readHeader().
 */
export function readEntryBuffer(fd, headerInfo, entry) {
  if (!entry || typeof entry.size !== 'number') throw new Error('Not a file entry');
  if (entry.unpacked) throw new Error('Unpacked entries are not supported by readEntryBuffer');
  if (entry.link) throw new Error('Link entries are not supported by readEntryBuffer');
  const offset = Number(entry.offset);
  if (!Number.isFinite(offset) || offset < 0) throw new Error(`Invalid asar offset: ${entry.offset}`);
  const buffer = Buffer.alloc(entry.size);
  if (entry.size === 0) return buffer;
  const absolute = headerInfo.dataStart + offset;
  if (fs.readSync(fd, buffer, 0, entry.size, absolute) !== entry.size) {
    throw new Error(`Unable to read asar entry at offset ${offset}`);
  }
  return buffer;
}

/** Every file/dir/link entry path in a header (posix, no leading slash). */
export function listEntries(header) {
  const result = [];
  const walk = (node, prefix) => {
    if (!node || typeof node !== 'object') return;
    if (node.files && typeof node.files === 'object') {
      for (const [name, child] of Object.entries(node.files)) {
        const childPath = prefix ? `${prefix}/${name}` : name;
        if (child && typeof child === 'object' && child.files) {
          walk(child, childPath);
        } else {
          result.push(childPath);
        }
      }
    }
  };
  walk(header, '');
  return result;
}
