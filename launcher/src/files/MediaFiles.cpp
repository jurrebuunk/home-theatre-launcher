#include "MediaFiles.h"

#include <QRegularExpression>
#include <QTimeZone>
#include <QSet>
#include <QtEndian>

namespace MediaFiles {

static QString extension(const QString &name)
{
    const int dot = int(name.lastIndexOf(QLatin1Char('.')));
    return dot < 0 ? QString() : name.mid(dot + 1).toLower();
}

static QString stem(const QString &name)
{
    const int dot = int(name.lastIndexOf(QLatin1Char('.')));
    return (dot < 0 ? name : name.left(dot)).toLower();
}

Kind kindOf(const QString &fileName)
{
    static const QSet<QString> images{
        "jpg", "jpeg", "jpe", "jfif", "png", "gif", "webp", "bmp", "tif", "tiff", "heic", "heif", "hif", "avif", "jxl",
        "dng", "cr2", "cr3", "nef", "nrw", "arw", "srf", "sr2", "orf", "rw2", "raf", "pef", "srw", "x3f", "erf", "kdc",
        "mrw", "3fr", "iiq", "rwl"};
    static const QSet<QString> videos{"mp4", "m4v", "mov", "qt", "mkv", "webm", "avi", "wmv", "3gp", "3g2", "mts",
                                      "m2ts", "ts", "mpg", "mpeg", "flv", "ogv", "vob"};
    const QString ext = extension(fileName);
    if (images.contains(ext))
        return Kind::Image;
    if (videos.contains(ext))
        return Kind::Video;
    return Kind::Other;
}

QString kindName(Kind kind)
{
    switch (kind) {
    case Kind::Folder: return QStringLiteral("folder");
    case Kind::Image: return QStringLiteral("image");
    case Kind::Video: return QStringLiteral("video");
    case Kind::Other: break;
    }
    return QStringLiteral("other");
}

bool isMotionPhoto(const QString &fileName)
{
    static const QRegularExpression re(QStringLiteral("(\\.MP\\.jpe?g$|^MVIMG_.*\\.jpe?g$|\\.MP$)"),
                                       QRegularExpression::CaseInsensitiveOption);
    return re.match(fileName).hasMatch();
}

QHash<QString, QString> livePairs(const QStringList &fileNames)
{
    QHash<QString, QString> videoByStem;
    for (const QString &n : fileNames) {
        const QString ext = extension(n);
        if (ext == QLatin1String("mov") || ext == QLatin1String("mp4"))
            videoByStem.insert(stem(n), n);
    }
    QHash<QString, QString> out;
    if (videoByStem.isEmpty())
        return out;
    for (const QString &n : fileNames) {
        if (kindOf(n) != Kind::Image)
            continue;
        const auto it = videoByStem.constFind(stem(n));
        if (it != videoByStem.cend())
            out.insert(n, it.value());
    }
    return out;
}

static bool validDate(int y, int m, int d)
{
    return y >= 1980 && y <= 2100 && QDate(y, m, d).isValid();
}

QDateTime dateFromName(const QString &fileName)
{
    // yyyy mm dd, separated or not, optionally followed by a time.
    static const QRegularExpression re(QStringLiteral(
        "(?<![0-9])((?:19|20)[0-9]{2})[-_.]?([01][0-9])[-_.]?([0-3][0-9])"
        "(?:[ _T.-]?([0-2][0-9])[-_.:]?([0-5][0-9])[-_.:]?([0-5][0-9]))?(?![0-9]{3})"));
    auto it = re.globalMatch(fileName);
    while (it.hasNext()) {
        const auto m = it.next();
        const int y = m.captured(1).toInt(), mo = m.captured(2).toInt(), d = m.captured(3).toInt();
        if (!validDate(y, mo, d))
            continue;
        QTime t(0, 0);
        if (!m.captured(4).isEmpty()) {
            const QTime tt(m.captured(4).toInt(), m.captured(5).toInt(), m.captured(6).toInt());
            if (tt.isValid())
                t = tt;
        }
        return QDateTime(QDate(y, mo, d), t);
    }
    return {};
}

QDate monthFromFileName(const QString &fileName)
{
    static const QRegularExpression re(QStringLiteral("(?<![0-9])((?:19|20)[0-9]{2})[-_.](0[1-9]|1[0-2])(?![0-9])"));
    const auto m = re.match(fileName);
    if (!m.hasMatch())
        return {};
    return QDate(m.captured(1).toInt(), m.captured(2).toInt(), 1);
}

int yearFromFileName(const QString &fileName)
{
    static const QRegularExpression re(QStringLiteral("^((?:19|20)[0-9]{2})[ _-]"));
    const auto m = re.match(fileName);
    return m.hasMatch() ? m.captured(1).toInt() : 0;
}

// ------------------------------------------------------------------ EXIF
namespace {
struct Tiff {
    const QByteArray &b;
    int base;
    bool le;
    quint16 u16(int at) const
    {
        if (at < 0 || at + 2 > b.size())
            return 0;
        const auto *p = reinterpret_cast<const uchar *>(b.constData() + at);
        return le ? qFromLittleEndian<quint16>(p) : qFromBigEndian<quint16>(p);
    }
    quint32 u32(int at) const
    {
        if (at < 0 || at + 4 > b.size())
            return 0;
        const auto *p = reinterpret_cast<const uchar *>(b.constData() + at);
        return le ? qFromLittleEndian<quint32>(p) : qFromBigEndian<quint32>(p);
    }
    QByteArray ascii(int entry) const
    {
        const quint32 count = u32(entry + 4);
        const int at = count <= 4 ? entry + 8 : base + int(u32(entry + 8));
        if (count == 0 || count > 256 || at < 0 || at + int(count) > b.size())
            return {};
        QByteArray s = b.mid(at, int(count));
        const int nul = int(s.indexOf('\0'));
        return (nul >= 0 ? s.left(nul) : s).trimmed();
    }
    // tag → entry offset in the IFD at `ifd` (relative to base)
    QHash<int, int> entries(quint32 ifd) const
    {
        QHash<int, int> out;
        const int at = base + int(ifd);
        const int n = u16(at);
        if (n <= 0 || n > 500)
            return out;
        for (int i = 0; i < n; ++i) {
            const int e = at + 2 + i * 12;
            if (e + 12 > b.size())
                break;
            out.insert(u16(e), e);
        }
        return out;
    }
};

QDateTime exifTime(const QByteArray &s)
{
    // "2024:08:12 19:42:05"
    const QDateTime t = QDateTime::fromString(QString::fromLatin1(s.left(19)), QStringLiteral("yyyy:MM:dd HH:mm:ss"));
    return t.isValid() && t.date().year() >= 1980 ? t : QDateTime();
}
} // namespace

Exif exif(const QByteArray &head)
{
    Exif out;
    int base = -1;
    const int marker = int(head.indexOf(QByteArrayLiteral("Exif\0\0")));
    if (marker >= 0)
        base = marker + 6;
    else if (head.startsWith("II*\0") || head.startsWith("MM\0*"))
        base = 0; // TIFF-based RAW (DNG, NEF, ARW, …)
    if (base < 0 || base + 8 > head.size())
        return out;
    const bool le = head.at(base) == 'I';
    Tiff t{head, base, le};
    if (t.u16(base + 2) != 42)
        return out;
    const auto ifd0 = t.entries(t.u32(base + 4));
    if (ifd0.contains(0x0110))
        out.camera = QString::fromUtf8(t.ascii(ifd0.value(0x0110)));
    if (ifd0.contains(0x8769)) {
        const auto sub = t.entries(t.u32(ifd0.value(0x8769) + 8));
        for (int tag : {0x9003, 0x9004})
            if (sub.contains(tag) && !out.taken.isValid())
                out.taken = exifTime(t.ascii(sub.value(tag)));
    }
    if (!out.taken.isValid() && ifd0.contains(0x0132))
        out.taken = exifTime(t.ascii(ifd0.value(0x0132)));
    return out;
}

QDateTime movieDate(const QByteArray &bytes)
{
    const int at = int(bytes.indexOf("mvhd"));
    if (at < 0 || at + 12 > bytes.size())
        return {};
    const auto *p = reinterpret_cast<const uchar *>(bytes.constData() + at + 4);
    const int version = p[0];
    quint64 secs = 0;
    if (version == 1) {
        if (at + 16 > bytes.size())
            return {};
        secs = qFromBigEndian<quint64>(p + 4);
    } else {
        secs = qFromBigEndian<quint32>(p + 4);
    }
    constexpr qint64 epoch1904 = 2082844800; // seconds from 1904-01-01 to 1970-01-01
    if (secs <= quint64(epoch1904) + 315532800) // before 1980: unset
        return {};
    return QDateTime::fromSecsSinceEpoch(qint64(secs) - epoch1904, QTimeZone::UTC).toLocalTime();
}

qint64 motionVideoOffset(const QByteArray &bytes, qint64 base)
{
    // The appended MP4 starts with a box "....ftyp" after the JPEG's end.
    int from = 0;
    while (true) {
        const int at = int(bytes.indexOf("ftyp", from));
        if (at < 0)
            return -1;
        const QByteArray brand = bytes.mid(at + 4, 4);
        if (at >= 4
            && (brand == "mp42" || brand == "isom" || brand == "mp41" || brand == "iso6" || brand == "qt  "
                || brand == "avc1" || brand == "MSNV" || brand.startsWith("3gp")))
            return base + at - 4;
        from = at + 4;
    }
}

// ------------------------------------------------------------------ sections
int monthFromName(const QString &text)
{
    static const QStringList en{"jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"};
    static const QStringList nl{"jan", "feb", "maa", "apr", "mei", "jun", "jul", "aug", "sep", "okt", "nov", "dec"};
    const QString t = text.trimmed().toLower();
    bool num = false;
    const int n = t.toInt(&num);
    if (num)
        return n >= 1 && n <= 12 ? n : 0;
    if (t.size() < 3)
        return 0;
    const QString p = t.left(3);
    for (int i = 0; i < 12; ++i)
        if (p == en.at(i) || p == nl.at(i))
            return i + 1;
    return 0;
}

static QString monthAlternatives()
{
    return QStringLiteral(
        "(?:[01]?[0-9]|jan(?:uary|uari)?|feb(?:ruary|ruari)?|mar(?:ch)?|maart|apr(?:il)?|may|mei|"
        "jun(?:e|i)?|jul(?:y|i)?|aug(?:ust|ustus)?|sep(?:t|tember)?|oct(?:ober)?|okt(?:ober)?|"
        "nov(?:ember)?|dec(?:ember)?)");
}

struct PartRe {
    QRegularExpression re;
    QStringList tokens; // token per capture group
    bool any = false;   // "**"
};

static PartRe compilePart(const QString &part)
{
    PartRe out;
    if (part == QLatin1String("**")) {
        out.any = true;
        return out;
    }
    QString re = QStringLiteral("^");
    static const QRegularExpression tok(QStringLiteral("\\{(year|month|day|title|any)\\}"));
    int pos = 0;
    auto lit = [&](const QString &s) {
        for (const QChar c : s) {
            if (c == QLatin1Char(' ') || c == QLatin1Char('-') || c == QLatin1Char('_') || c == QLatin1Char('.'))
                re += QStringLiteral("[ \\-_.]+");
            else
                re += QRegularExpression::escape(QString(c));
        }
    };
    auto it = tok.globalMatch(part);
    while (it.hasNext()) {
        const auto m = it.next();
        lit(part.mid(pos, m.capturedStart() - pos));
        const QString t = m.captured(1);
        if (t == QLatin1String("year"))
            re += QStringLiteral("((?:19|20)[0-9]{2})");
        else if (t == QLatin1String("month"))
            re += QStringLiteral("(") + monthAlternatives() + QStringLiteral(")");
        else if (t == QLatin1String("day"))
            re += QStringLiteral("([0-3]?[0-9])");
        else if (t == QLatin1String("title"))
            re += QStringLiteral("(.+?)");
        else
            re += QStringLiteral("(.+?)");
        out.tokens << t;
        pos = m.capturedEnd();
    }
    lit(part.mid(pos));
    re += QStringLiteral("$");
    out.re = QRegularExpression(re, QRegularExpression::CaseInsensitiveOption);
    return out;
}

static bool matchFrom(const QList<PartRe> &parts, int pi, const QStringList &folders, int fi, Section &s)
{
    if (pi == parts.size())
        return true; // deeper folders than the pattern: fine
    const PartRe &p = parts.at(pi);
    if (p.any) {
        for (int skip = fi; skip <= folders.size(); ++skip) {
            Section t = s;
            if (matchFrom(parts, pi + 1, folders, skip, t)) {
                s = t;
                return true;
            }
        }
        return false;
    }
    if (fi >= folders.size())
        return false;
    const auto m = p.re.match(folders.at(fi));
    if (!m.hasMatch())
        return false;
    Section t = s;
    for (int i = 0; i < p.tokens.size(); ++i) {
        const QString v = m.captured(i + 1);
        const QString &tk = p.tokens.at(i);
        if (tk == QLatin1String("year"))
            t.year = v.toInt();
        else if (tk == QLatin1String("month"))
            t.month = monthFromName(v);
        else if (tk == QLatin1String("day"))
            t.day = v.toInt();
        else if (tk == QLatin1String("title"))
            t.title = v.trimmed();
    }
    if (!matchFrom(parts, pi + 1, folders, fi + 1, t))
        return false;
    s = t;
    return true;
}

Section matchPattern(const QString &pattern, const QStringList &folders)
{
    QList<PartRe> parts;
    for (const QString &p : pattern.split(QLatin1Char('/'), Qt::SkipEmptyParts))
        parts << compilePart(p);
    Section s;
    if (parts.isEmpty() || !matchFrom(parts, 0, folders, 0, s))
        return {};
    if (s.year == 0 && s.title.isEmpty())
        return {};
    if (s.month == 0)
        s.day = 0;
    if (s.day && !QDate(s.year, s.month, s.day).isValid())
        s.day = 0;
    s.ok = true;
    return s;
}

Section matchPatterns(const QStringList &patterns, const QStringList &folders)
{
    for (const QString &p : patterns) {
        const Section s = matchPattern(p, folders);
        if (s.ok)
            return s;
    }
    return {};
}

} // namespace MediaFiles
