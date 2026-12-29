// Where OLAT paths live. The GUI and the .command files write them as /Volumes/webdav/..., the
// Finder mount of https://lms.uzh.ch/webdav/. The older spelling /Volumes/lms.uzh.ch/webdav/...
// (mount of the server root, which OLAT staff report as unreliable) is translated on input.
// Same rules as resolve_olat_path / olat_mount_point in olat-common.sh.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory()
  else root.CMVolume = factory()
})(typeof self !== 'undefined' ? self : this, function () {
  const PREFIX = '/Volumes/webdav'
  const LEGACY = '/Volumes/lms.uzh.ch/webdav'

  const under = (p, dir) => p === dir || p.startsWith(dir + '/')

  // Old spelling -> /Volumes/webdav/...; every other path is returned unchanged.
  function normalize(p, prefix) {
    if (typeof p !== 'string') return p
    const clean = p.replace(/\/{2,}/g, '/')
    return under(clean, LEGACY) ? (prefix || PREFIX) + clean.slice(LEGACY.length) : p
  }

  const isOlat = (p, prefix) => typeof p === 'string' && under(normalize(p, prefix), prefix || PREFIX)

  // Finds OLAT's mount point in the output of `mount`, or null. "webdav" is a generic volume
  // name, so the server address decides, and the mount point may be /Volumes/webdav-1.
  function mountPoint(mountOutput) {
    for (const l of String(mountOutput).split('\n')) {
      const m = /^https?:\/\/(?:[^/]*@)?lms\.uzh\.ch(?::\d+)?\/webdav\/? on (\/.*) \(webdav/.exec(l)
      if (m) return m[1]
    }
    return null
  }

  // The path to read an OLAT path from, given the mount point; null when not mounted.
  const browsePath = (p, prefix, mount) => mount ? mount + normalize(p, prefix).slice((prefix || PREFIX).length) : null

  return { PREFIX, LEGACY, isOlat, normalize, mountPoint, browsePath }
})
