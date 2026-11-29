-- Run against a COPY of ~/Pictures/Photos Library.photoslibrary/database/Photos.sqlite (+ -wal, -shm).
-- Baseline 2026-11-28 (Nico's library): personal visible 20,534 / 196.1 GB; shared 10,983 / 93.6 GB; shared added by current user 7,650 / 67.3 GB.

-- Items and original bytes by library scope, PhotoKit-visible only (ZSAVEDASSETTYPE 4 = Shared Album items, 12 = Shared with You; PhotoKit's default fetch excludes both)
SELECT (z.ZLIBRARYSCOPE IS NOT NULL) AS shared, COUNT(*), ROUND(SUM(a.ZORIGINALFILESIZE)/1e9,1) AS gb
FROM ZASSET z JOIN ZADDITIONALASSETATTRIBUTES a ON a.ZASSET = z.Z_PK
WHERE z.ZTRASHEDSTATE = 0 AND z.ZSAVEDASSETTYPE NOT IN (4,12)
GROUP BY 1;

-- Shared items by contributor (some assets have >1 contributor row, so counts can overlap)
SELECT p.ZISCURRENTUSER, COUNT(*), ROUND(SUM(a.ZORIGINALFILESIZE)/1e9,1)
FROM ZASSET z JOIN ZADDITIONALASSETATTRIBUTES a ON a.ZASSET = z.Z_PK
JOIN ZASSETCONTRIBUTOR c ON c.Z3LIBRARYSCOPEASSETCONTRIBUTORS = z.Z_PK
JOIN ZSHAREPARTICIPANT p ON p.Z_PK = c.ZPARTICIPANT
WHERE z.ZTRASHEDSTATE = 0 GROUP BY 1;

-- Current user's role in the Shared Library (Z_ENT 73 = library scope on this macOS; observed 1 = organizer, 2 = participant)
SELECT p.ZISCURRENTUSER, p.ZPARTICIPANTROLE FROM ZSHAREPARTICIPANT p
WHERE p.ZSHARE IN (SELECT Z_PK FROM ZSHARE WHERE ZSCOPETYPE = 4);
