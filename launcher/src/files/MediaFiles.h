#pragma once

#include <QByteArray>
#include <QDateTime>
#include <QHash>
#include <QString>
#include <QStringList>

// What a file in a share is, how it pairs and when it was taken. Pure
// helpers (no I/O beyond the bytes handed in), unit tested.
namespace MediaFiles {

enum class Kind { Folder, Image, Video, Other };

Kind kindOf(const QString &fileName);
QString kindName(Kind kind); // folder | image | video | other

// Google / Samsung motion photos: a JPEG with the video appended
// (PXL_….MP.jpg, MVIMG_….jpg).
bool isMotionPhoto(const QString &fileName);

// Live Photos: in one folder, IMG_0412.HEIC + IMG_0412.MOV are one item.
// Maps each still's name to its video's name.
QHash<QString, QString> livePairs(const QStringList &fileNames);

// A date in a file name: IMG_20240603_184412, PXL_20240603…, 2024-06-03 18.44.12,
// IMG-20240603-WA0001, Screenshot_2024-06-03-…; invalid when none.
QDateTime dateFromName(const QString &fileName);
// Only a year and month in a file name (2023-01_screenshot4.png): its first day.
QDate monthFromFileName(const QString &fileName);
// Only a year at the start of a file name (2024_Snapchat-1005970793.jpg): 0 when none.
int yearFromFileName(const QString &fileName);

// EXIF DateTimeOriginal (else DateTime) and camera model from the first bytes of
// a JPEG, HEIC, TIFF or RAW file: the TIFF block after "Exif\0\0" (or at the start).
struct Exif {
    QDateTime taken;
    QString camera;
};
Exif exif(const QByteArray &head);
// Creation time of a MP4 / MOV (mvhd atom) found in these bytes; invalid when none.
QDateTime movieDate(const QByteArray &bytes);
// Offset of the MP4 inside a motion photo (its "ftyp" box), or -1.
qint64 motionVideoOffset(const QByteArray &bytes, qint64 base = 0);

// Folder names → date and title. A pattern is matched against the folders
// of a picture below its gallery folder, part by part:
//   {year} {month} {day} {title} {any}, and ** for any number of folders.
// Space, -, _ and . between parts all match each other; months may be
// numbers or English / Dutch names. Deeper folders than the pattern are fine.
struct Section {
    bool ok = false;
    int year = 0;
    int month = 0; // 0: unknown
    int day = 0;
    QString title;
};
Section matchPattern(const QString &pattern, const QStringList &folders);
Section matchPatterns(const QStringList &patterns, const QStringList &folders);

int monthFromName(const QString &text); // "Aug", "augustus", "8" → 8; 0 when none

} // namespace MediaFiles
