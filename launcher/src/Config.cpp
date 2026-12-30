#include "Config.h"

#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaEnum>
#include <QRegularExpression>
#include <QSet>

namespace {

QVariantMap merged(const QVariantMap &defaults, const QVariantMap &overrides)
{
    QVariantMap out = defaults;
    for (auto it = overrides.cbegin(); it != overrides.cend(); ++it) {
        if (it.value().isNull())
            continue;
        if (it.value().typeId() == QMetaType::QVariantMap && out.value(it.key()).typeId() == QMetaType::QVariantMap)
            out.insert(it.key(), merged(out.value(it.key()).toMap(), it.value().toMap()));
        else
            out.insert(it.key(), it.value());
    }
    return out;
}

QStringList toStringList(const QJsonValue &v)
{
    QStringList out;
    for (const auto &e : v.toArray())
        out << e.toString();
    return out;
}

bool positive(const QVariant &v) { return v.toDouble() > 0; }

} // namespace

QVariantMap ShareSpec::toVariant() const
{
    return {{QStringLiteral("id"), id}, {QStringLiteral("label"), label}, {QStringLiteral("path"), path},
            {QStringLiteral("kind"), kind}, {QStringLiteral("gallery"), gallery},
            {QStringLiteral("onlyMedia"), onlyMedia}, {QStringLiteral("browse"), browse}};
}

QVariantMap AppSpec::toVariant() const
{
    QVariantList shareList;
    for (const ShareSpec &s : shares)
        shareList << s.toVariant();
    return {
        {QStringLiteral("shares"), shareList},
        {QStringLiteral("id"), id},
        {QStringLiteral("label"), label},
        {QStringLiteral("description"), description},
        {QStringLiteral("icon"), icon},
        {QStringLiteral("type"), type},
        {QStringLiteral("hidden"), hidden},
        {QStringLiteral("backdrop"), backdrop},
        {QStringLiteral("meta"), meta},
        {QStringLiteral("saveSlots"), saveSlots},
        {QStringLiteral("players"), players},
        {QStringLiteral("playersLabel"), playersLabel},
        {QStringLiteral("backdropFanart"), backdropFanartKind.isEmpty() ? QVariantMap()
                                           : QVariantMap{{"kind", backdropFanartKind}, {"id", backdropFanartId}}},
        {QStringLiteral("backdropOn"), backdropOn},
        {QStringLiteral("suspend"), QVariantMap{{"enable", suspendEnable}, {"whileSuspended", whileSuspended},
                                                {"exclusive", exclusive}}},
    };
}

Config::Config(QObject *parent)
    : QObject(parent)
{
    setDefaults();
    resolveKeys();
}

void Config::setDefaults()
{
    // Flatwork TV tokens (px at 1920×1080, multiplied by uiScale).
    m_colors = {
        {"bg", "#1b1818"}, {"sheet", "#1b1818"}, {"card", "#221e1e"}, {"raised", "#2a2525"}, {"line", "#3a3434"},
        {"heading", "#ece9e9"}, {"text", "#c4c1c1"}, {"muted", "#9a9595"}, {"faint", "#6e6868"},
        {"accent", "#8aa1a8"}, {"focusRing", "#ece9e9"}, {"success", "#8fae9a"},
        {"warning", "#c2a27d"}, {"danger", "#c97070"}, {"scrim", "#1b1818"},
    };
    m_fonts = {
        {"ui", "Geist"},
        {"mono", "IBM Plex Mono"},
        {"sizes", QVariantMap{{"hero", 112}, {"display", 64}, {"title", 44}, {"item", 28}, {"body", 26},
                              {"meta", 22}, {"clock", 34}, {"value", 20}, {"code", 96},
                              {"idleClock", 280}, {"idleDate", 48}}},
    };
    m_layout = {
        {"cursor", QVariantMap{{"hideAfter", 3}}},
        {"uiScale", 1.0}, {"safeMargin", 96}, {"safeMarginVertical", 54},
        {"focus", QVariantMap{{"scale", 1.08}, {"ring", 4}, {"offset", 6}, {"dimRest", 0.55}}},
        {"radius", QVariantMap{{"card", 20}, {"sheet", 28}, {"key", 18}}},
        {"sheet", QVariantMap{{"width", 960}, {"inset", 32}, {"padding", 44}}},
        {"motion", QVariantMap{{"focus", 180}, {"backdrop", 400}, {"sheet", 240}}},
        // The focused item's picture fills the screen behind home and the libraries.
        {"backdrop", QVariantMap{{"follow", "focus"}, {"scrim", 0.7}, {"blur", 24}}},
        {"scrim", QVariantMap{{"overlay", 0.35}, {"dialog", 0.75}}},
        {"tile", QVariantMap{{"width", 400}, {"height", 225}}},
        {"iconSize", 128}, {"gap", 40},
        {"boxArt", QVariantMap{{"width", 260}, {"height", 347}, {"gap", 36}}},
        {"glyphStyle", "mono"},
        // Shown when nothing focused has a picture of its own.
        {"background", QVariantMap{{"type", "image"}, {"color", QString()}, {"image", "builtin:lake"},
                                   {"images", QStringList()}, {"directory", QString()}, {"interval", 30},
                                   {"fadeMs", 1500}, {"shuffle", false}, {"video", QString()},
                                   {"fill", "cover"}, {"dim", 0.0}, {"blur", 0}}},
    };
    m_input = {
        {"confirmButton", "south"}, {"homeHoldMs", 1000}, {"repeatDelayMs", 400},
        {"repeatIntervalMs", 120}, {"stickDeadzone", 0.5}, {"controllerIdleMinutes", 0},
        {"gamepadHomeCodes", QStringList{"BTN_MODE", "KEY_HOMEPAGE"}},
        {"keyboardHomeCodes", QStringList{"KEY_HOMEPAGE", "KEY_HOME"}},
        {"keys", QVariantMap{{"select", QStringList{"Return", "Enter", "Space", "Select"}},
                             {"back", QStringList{"Escape", "Back", "Backspace"}}}},
        {"defaultGlyphs", "xbox"},
        {"devices", QVariantList()},
    };
    m_bluetooth = {
        {"enable", true}, {"adapter", QString()}, {"discoveryTimeout", 30},
        {"pairingTimeout", 60}, {"agentCapability", "KeyboardDisplay"},
    };
    m_internet = {
        {"interface", "eth0"}, {"url", "https://www.google.com/generate_204"},
        {"expectStatus", 204}, {"dnsHost", QString()}, {"timeout", 5},
        {"interval", 30}, {"offlineInterval", 5},
    };
    m_clock = {{"format", "HH:mm"}, {"dateFormat", "dddd d MMMM"}, {"locale", "en_GB"}, {"timeZone", QString()}};
    m_network = {{"scanDuration", 10}};
    m_sound = {
        {"enable", true}, {"labels", QVariantMap()}, {"hidden", QStringList()}, {"step", 5},
        {"maxVolume", 100}, {"volumeKeys", true}, {"pactl", QString()},
    };
    m_notifications = {
        {"enable", true}, {"timeoutMs", 4000}, {"batteryLow", 20}, {"batteryCritical", 10},
        {"criticalRepeatMinutes", 5},
    };
    m_moonlight = {{"discovery", true}, {"refreshSeconds", 5}, {"pairTimeout", 180}};
    m_scraper = {{"enable", false}, {"language", "en"}, {"steamGridDbKeyFile", QString()},
                 {"fanartKeyFile", QString()}, {"tmdbKeyFile", QString()}};
    m_suspend = {{"max", 3}};
    m_overlay = {
        {"enable", true}, {"gamepadCodes", QStringList{"BTN_MODE"}}, {"keyboardCodes", QStringList{"KEY_HOMEPAGE"}},
        {"dim", 0.5}, {"grabControllers", true},
    };
    m_idle = {
        {"enable", true}, {"timeout", 300}, {"showStatus", true},
        {"nowPlaying", QVariantMap{{"enable", true}, {"fanart", true}}},
        {"background", QVariantMap{{"type", "image"}, {"color", QString()}, {"image", "builtin:dusk"},
                                   {"images", QStringList()}, {"directory", QString()}, {"interval", 30},
                                   {"fadeMs", 1500}, {"shuffle", false}, {"video", QString()}, {"muted", true},
                                   {"fill", "cover"}, {"dim", 0.25}, {"blur", 0}}},
    };
}

int Config::qtKeyFromName(const QString &name)
{
    static const QMetaEnum e = QMetaEnum::fromType<Qt::Key>();
    bool ok = false;
    const int v = e.keyToValue(QByteArray("Key_" + name.toLatin1()), &ok);
    return ok ? v : -1;
}

void Config::resolveKeys()
{
    m_selectKeys.clear();
    m_backKeys.clear();
    const QVariantMap keys = m_input.value("keys").toMap();
    for (const auto &n : keys.value("select").toStringList()) {
        const int k = qtKeyFromName(n);
        if (k < 0)
            m_errors << QStringLiteral("behavior.input.keys.select: unknown key '%1'").arg(n);
        else
            m_selectKeys << k;
    }
    for (const auto &n : keys.value("back").toStringList()) {
        const int k = qtKeyFromName(n);
        if (k < 0)
            m_errors << QStringLiteral("behavior.input.keys.back: unknown key '%1'").arg(n);
        else
            m_backKeys << k;
    }
}

bool Config::loadFile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        m_errors << QStringLiteral("cannot read %1: %2").arg(path, f.errorString());
        return false;
    }
    return loadJson(f.readAll());
}

bool Config::loadJson(const QByteArray &json)
{
    m_errors.clear();
    QJsonParseError perr;
    const QJsonDocument doc = QJsonDocument::fromJson(json, &perr);
    if (!doc.isObject()) {
        m_errors << QStringLiteral("invalid JSON: %1").arg(perr.errorString());
        return false;
    }
    const QJsonObject root = doc.object();
    if (root.value("version").toInt() != SchemaVersion) {
        m_errors << QStringLiteral("unsupported config version %1 (expected %2)")
                        .arg(root.value("version").toInt()).arg(SchemaVersion);
        return false;
    }

    setDefaults();
    const QVariantMap appearance = root.value("appearance").toObject().toVariantMap();
    const QVariantMap behavior = root.value("behavior").toObject().toVariantMap();
    m_colors = merged(m_colors, appearance.value("colors").toMap());
    m_fonts = merged(m_fonts, appearance.value("fonts").toMap());
    QVariantMap layout = appearance;
    layout.remove("colors");
    layout.remove("fonts");
    m_layout = merged(m_layout, layout);
    m_input = merged(m_input, behavior.value("input").toMap());
    m_bluetooth = merged(m_bluetooth, behavior.value("bluetooth").toMap());
    m_internet = merged(m_internet, behavior.value("internet").toMap());
    m_clock = merged(m_clock, behavior.value("clock").toMap());
    m_network = merged(m_network, behavior.value("network").toMap());
    m_idle = merged(m_idle, behavior.value("idle").toMap());
    m_overlay = merged(m_overlay, behavior.value("overlay").toMap());
    m_sound = merged(m_sound, behavior.value("sound").toMap());
    m_notifications = merged(m_notifications, behavior.value("notifications").toMap());
    m_moonlight = merged(m_moonlight, behavior.value("moonlight").toMap());
    m_scraper = merged(m_scraper, behavior.value("scraper").toMap());
    m_suspend = merged(m_suspend, behavior.value("suspend").toMap());
    if (m_suspend.value("max").toInt() < 0)
        m_errors << QStringLiteral("behavior.suspend.max must be >= 0");
    if (m_moonlight.value("refreshSeconds").toInt() <= 0 || m_moonlight.value("pairTimeout").toInt() <= 0)
        m_errors << QStringLiteral("behavior.moonlight: refreshSeconds and pairTimeout must be > 0");
    if (m_sound.value("step").toInt() <= 0 || m_sound.value("maxVolume").toInt() <= 0 || m_sound.value("maxVolume").toInt() > 150)
        m_errors << QStringLiteral("behavior.sound: step must be > 0 and maxVolume in 1..150");
    if (m_notifications.value("batteryCritical").toInt() > m_notifications.value("batteryLow").toInt())
        m_errors << QStringLiteral("behavior.notifications: batteryCritical must be <= batteryLow");
    if (m_notifications.value("timeoutMs").toInt() <= 0 || m_notifications.value("criticalRepeatMinutes").toInt() <= 0)
        m_errors << QStringLiteral("behavior.notifications: timeoutMs and criticalRepeatMinutes must be > 0");

    // Validate appearance.
    static const QRegularExpression colorRe(QStringLiteral("^#[0-9a-fA-F]{6}$"));
    for (auto it = m_colors.cbegin(); it != m_colors.cend(); ++it)
        if (!colorRe.match(it.value().toString()).hasMatch())
            m_errors << QStringLiteral("appearance.colors.%1: invalid colour '%2'").arg(it.key(), it.value().toString());
    const QVariantMap sizes = m_fonts.value("sizes").toMap();
    for (auto it = sizes.cbegin(); it != sizes.cend(); ++it)
        if (!positive(it.value()))
            m_errors << QStringLiteral("appearance.fonts.sizes.%1 must be > 0").arg(it.key());
    const QVariantMap tile = m_layout.value("tile").toMap();
    for (const char *k : {"width", "height"})
        if (!positive(tile.value(k)))
            m_errors << QStringLiteral("appearance.tile.%1 must be > 0").arg(k);
    const QVariantMap boxArt = m_layout.value("boxArt").toMap();
    for (const char *k : {"width", "height"})
        if (!positive(boxArt.value(k)))
            m_errors << QStringLiteral("appearance.boxArt.%1 must be > 0").arg(k);
    if (!positive(m_layout.value("iconSize")))
        m_errors << QStringLiteral("appearance.iconSize must be > 0");
    for (const char *k : {"safeMargin", "safeMarginVertical", "gap"})
        if (m_layout.value(k).toDouble() < 0)
            m_errors << QStringLiteral("appearance.%1 must be >= 0").arg(k);
    const QVariantMap focus = m_layout.value("focus").toMap();
    if (focus.value("scale").toDouble() < 1 || focus.value("scale").toDouble() > 1.5)
        m_errors << QStringLiteral("appearance.focus.scale must be in [1, 1.5]");
    if (focus.value("dimRest").toDouble() < 0 || focus.value("dimRest").toDouble() > 1)
        m_errors << QStringLiteral("appearance.focus.dimRest must be in [0, 1]");
    if (focus.value("ring").toDouble() < 0 || focus.value("offset").toDouble() < 0)
        m_errors << QStringLiteral("appearance.focus.ring and offset must be >= 0");
    const QVariantMap backdrop = m_layout.value("backdrop").toMap();
    if (!QStringList{"focus", "fixed"}.contains(backdrop.value("follow").toString()))
        m_errors << QStringLiteral("appearance.backdrop.follow must be focus or fixed");
    if (backdrop.value("scrim").toDouble() < 0 || backdrop.value("scrim").toDouble() > 1)
        m_errors << QStringLiteral("appearance.backdrop.scrim must be in [0, 1]");
    if (backdrop.value("blur").toDouble() < 0 || backdrop.value("blur").toDouble() > MaxBlur)
        m_errors << QStringLiteral("appearance.backdrop.blur must be in [0, %1]").arg(MaxBlur);
    for (const QString &k : {QStringLiteral("radius"), QStringLiteral("sheet"), QStringLiteral("motion"), QStringLiteral("scrim")}) {
        const QVariantMap m = m_layout.value(k).toMap();
        for (auto it = m.cbegin(); it != m.cend(); ++it)
            if (it.value().toDouble() < 0 || (k == QLatin1String("scrim") && it.value().toDouble() > 1))
                m_errors << QStringLiteral("appearance.%1.%2 is out of range").arg(k, it.key());
    }
    const double scale = m_layout.value("uiScale").toDouble();
    if (scale <= 0 || scale > 4)
        m_errors << QStringLiteral("appearance.uiScale must be in (0, 4]");

    validateIdle();
    validateDevices();
    validateBackground(QStringLiteral("appearance.background"), m_layout.value("background").toMap());
    if (m_input.value("controllerIdleMinutes").toDouble() < 0)
        m_errors << QStringLiteral("behavior.input.controllerIdleMinutes must be >= 0");
    if (m_overlay.value("dim").toDouble() < 0 || m_overlay.value("dim").toDouble() > 1)
        m_errors << QStringLiteral("behavior.overlay.dim must be in [0, 1]");
    if (m_network.value("scanDuration").toInt() <= 0)
        m_errors << QStringLiteral("behavior.network.scanDuration must be > 0");

    // Apps.
    m_apps.clear();
    QSet<QString> ids;
    static const QRegularExpression idRe(QStringLiteral("^[a-z0-9][a-z0-9-]*$"));
    for (const auto &v : root.value("apps").toArray()) {
        const QJsonObject o = v.toObject();
        AppSpec a;
        a.id = o.value("id").toString();
        a.label = o.value("label").toString();
        a.description = o.value("description").toString();
        a.icon = o.value("icon").toString();
        // backdrop: a picture, or {image, fanart: {movie|tv|artist: id}, on: [home, sleep]}
        if (o.value("backdrop").isObject()) {
            const QJsonObject b = o.value("backdrop").toObject();
            a.backdrop = b.value("image").toString();
            const QJsonObject f = b.value("fanart").toObject();
            for (const char *kind : {"movie", "tv", "artist"})
                if (f.contains(QLatin1String(kind))) {
                    a.backdropFanartKind = QLatin1String(kind);
                    a.backdropFanartId = f.value(QLatin1String(kind)).toVariant().toString();
                }
            if (b.contains("on"))
                a.backdropOn = toStringList(b.value("on"));
        } else {
            a.backdrop = o.value("backdrop").toString();
        }
        const QJsonObject suspend = o.value("suspend").toObject();
        a.suspendEnable = suspend.value("enable").toBool(true);
        a.whileSuspended = suspend.value("whileSuspended").toString(QStringLiteral("play"));
        a.exclusive = suspend.value("exclusive").toString();
        a.meta = o.value("meta").toString();
        const QJsonObject saves = o.value("saveStates").toObject();
        a.saveSlots = saves.value("slots").toInt(0);
        a.players = o.value("players").toInt(0);
        a.playersLabel = o.value("playersLabel").toString(QStringLiteral("Players"));
        a.saveCommand = toStringList(saves.value("save"));
        a.loadCommand = toStringList(saves.value("load"));
        a.type = o.value("type").toString(QStringLiteral("app"));
        a.hidden = o.value("hidden").toBool(false);
        a.streamArguments = toStringList(o.value("streamArguments"));
        const QJsonObject library = o.value("library").toObject();
        a.libraryDirectories = toStringList(library.value("directories"));
        a.libraryExtensions = toStringList(library.value("extensions"));
        a.libraryArguments = toStringList(library.value("arguments"));
        for (const auto &sv : o.value("files").toObject().value("shares").toArray()) {
            const QJsonObject so = sv.toObject();
            ShareSpec s;
            s.id = so.value("id").toString();
            s.label = so.value("label").toString(s.id);
            s.path = so.value("path").toString();
            s.kind = so.value("kind").toString(QStringLiteral("local"));
            s.onlyMedia = so.value("onlyMedia").toBool(false);
            s.browse = toStringList(so.value("browse"));
            const QJsonObject g = so.value("gallery").toObject();
            s.gallery = g.value("enable").toBool(false);
            for (const auto &fv : g.value("folders").toArray()) {
                GalleryFolder f;
                if (fv.isString()) {
                    f.path = fv.toString();
                } else {
                    const QJsonObject fo = fv.toObject();
                    f.path = fo.value("path").toString();
                    f.recursive = fo.value("recursive").toBool(true);
                    f.exclude = toStringList(fo.value("exclude"));
                }
                s.folders << f;
            }
            s.patterns = toStringList(g.value("sections"));
            if (!g.contains("sections"))
                s.patterns = {QStringLiteral("{year}/{year}-{month}-{day} {title}"), QStringLiteral("{year}-{month}-{day} {title}"),
                              QStringLiteral("{year}/{month} {any}"), QStringLiteral("{year}/{title}"),
                              QStringLiteral("{title} {year}")};
            a.shares << s;
        }
        a.command = toStringList(o.value("command"));
        const QJsonObject env = o.value("environment").toObject();
        for (auto it = env.begin(); it != env.end(); ++it)
            a.environment << it.key() + QLatin1Char('=') + it.value().toString();
        a.workingDirectory = o.value("workingDirectory").toString();
        a.systemUnits = toStringList(o.value("systemUnits"));
        a.stopCommand = toStringList(o.value("stopCommand"));
        const QJsonObject ready = o.value("ready").toObject();
        const QJsonObject win = ready.value("window").toObject();
        a.readyAppId = win.value("appId").toString();
        a.readyAppIdRegex = win.value("appIdRegex").toString();
        a.readyTitleRegex = win.value("titleRegex").toString();
        a.readyAnyWindow = win.value("any").toBool(false);
        a.readyWindowOptional = win.value("optional").toBool(false);
        a.readyDbusName = ready.value("dbusName").toString();
        const QJsonObject exitWhen = o.value("exitWhen").toObject();
        a.exitOnUnitExit = exitWhen.value("unitExit").toBool(true);
        a.exitOnWindowClosed = exitWhen.value("windowClosed").toBool(a.hasWindowRule());
        a.exitOnDbusNameLost = exitWhen.value("dbusNameLost").toBool(!a.readyDbusName.isEmpty());
        const QJsonObject timeouts = o.value("timeouts").toObject();
        a.startTimeout = timeouts.value("start").toInt(30);
        a.stopTimeout = timeouts.value("stop").toInt(10);
        const QJsonObject hooks = o.value("hooks").toObject();
        a.preStart = toStringList(hooks.value("preStart"));
        a.postStop = toStringList(hooks.value("postStop"));
        a.hookTimeout = hooks.value("timeout").toInt(15);

        const QString where = QStringLiteral("apps.%1").arg(a.id.isEmpty() ? QStringLiteral("?") : a.id);
        if (!idRe.match(a.id).hasMatch())
            m_errors << where + QStringLiteral(": invalid id");
        if (ids.contains(a.id))
            m_errors << where + QStringLiteral(": duplicate id");
        ids.insert(a.id);
        if (!a.icon.isEmpty() && !a.icon.startsWith(QLatin1Char('/')) && !a.icon.startsWith(QLatin1String("builtin:")))
            m_errors << where + QStringLiteral(": icon must be an absolute path or builtin:<name>");
        else if (a.icon.startsWith(QLatin1Char('/')) && !QFileInfo::exists(a.icon))
            m_errors << where + QStringLiteral(": icon %1 does not exist").arg(a.icon);
        else if (a.icon.startsWith(QLatin1String("builtin:"))
                 && !QFileInfo::exists(QStringLiteral(":/apps/%1.svg").arg(a.icon.mid(8))))
            m_errors << where + QStringLiteral(": unknown builtin icon '%1'").arg(a.icon);
        if (a.label.isEmpty())
            m_errors << where + QStringLiteral(": empty label");
        if (!a.backdrop.isEmpty() && !a.backdrop.startsWith(QLatin1Char('/')) && !a.backdrop.startsWith(QLatin1String("builtin:")))
            m_errors << where + QStringLiteral(": backdrop must be an absolute path");
        if (!QStringList{"play", "mute", "freeze"}.contains(a.whileSuspended))
            m_errors << where + QStringLiteral(": suspend.whileSuspended must be play, mute or freeze");
        for (const QString &on : a.backdropOn)
            if (on != QLatin1String("home") && on != QLatin1String("sleep"))
                m_errors << where + QStringLiteral(": backdrop.on may only contain home and sleep");
        if (a.saveSlots < 0 || a.saveSlots > 10)
            m_errors << where + QStringLiteral(": saveStates.slots must be in 0..10");
        if (a.saveSlots > 0 && (a.saveCommand.isEmpty() || a.loadCommand.isEmpty()))
            m_errors << where + QStringLiteral(": saveStates needs save and load commands");
        if (!QStringList{"app", "moonlight", "library", "web", "files"}.contains(a.type))
            m_errors << where + QStringLiteral(": type must be app, moonlight, library, web or files");
        if (a.type == QLatin1String("files")) {
            QSet<QString> shareIds;
            for (const ShareSpec &s : a.shares) {
                if (!idRe.match(s.id).hasMatch() || shareIds.contains(s.id))
                    m_errors << where + QStringLiteral(": share '%1' needs a unique id").arg(s.id);
                shareIds.insert(s.id);
                if (!s.path.startsWith(QLatin1Char('/')))
                    m_errors << where + QStringLiteral(": share '%1' path must be absolute").arg(s.id);
            }
            if (a.shares.isEmpty())
                m_errors << where + QStringLiteral(": files needs at least one share");
        }
        if (a.type == QLatin1String("library")) {
            if (a.libraryDirectories.isEmpty() || a.libraryExtensions.isEmpty())
                m_errors << where + QStringLiteral(": library needs directories and extensions");
            for (const QString &d : a.libraryDirectories)
                if (!d.startsWith(QLatin1Char('/')))
                    m_errors << where + QStringLiteral(": library directory '%1' must be absolute").arg(d);
            if (!a.libraryArguments.join(QLatin1Char(' ')).contains(QLatin1String("{file}")))
                m_errors << where + QStringLiteral(": library.arguments must contain {file}");
        }
        // Files apps start nothing: the tile opens the shares.
        if (a.type != QLatin1String("files")) {
            if (a.command.isEmpty() || a.command.first().isEmpty())
                m_errors << where + QStringLiteral(": empty command");
            else if (!a.command.first().startsWith(QLatin1Char('/')))
                m_errors << where + QStringLiteral(": command[0] must be an absolute path");
        }
        if (a.startTimeout <= 0 || a.stopTimeout <= 0 || a.hookTimeout <= 0)
            m_errors << where + QStringLiteral(": timeouts must be > 0");
        for (const QString &re : {a.readyAppIdRegex, a.readyTitleRegex})
            if (!re.isEmpty() && !QRegularExpression(re).isValid())
                m_errors << where + QStringLiteral(": invalid regex '%1'").arg(re);
        m_apps << a;
    }
    parseSections(root.value("sections").toArray());

    resolveKeys();
    return m_errors.isEmpty();
}

void Config::validateDevices()
{
    static const QStringList bases{"xbox", "playstation", "wii", "keyboard", "remote"};
    static const QStringList actions{"select", "back", "home", "delete", "menu", "alt", "volumeUp", "volumeDown"};
    static const QRegularExpression usbId(QStringLiteral("^[0-9a-fA-F]{4}$"));
    QSet<QString> ids;
    for (const QVariant &v : m_input.value("devices").toList()) {
        const QVariantMap d = v.toMap();
        const QString id = d.value("id").toString();
        const QString where = QStringLiteral("behavior.input.devices.%1").arg(id);
        if (id.isEmpty() || bases.contains(id) || ids.contains(id))
            m_errors << QStringLiteral("behavior.input.devices: id '%1' is empty, built in or duplicated").arg(id);
        ids.insert(id);
        for (const char *k : {"vendor", "product"}) {
            const QString n = d.value(k).toString();
            if (!n.isEmpty() && !usbId.match(n).hasMatch())
                m_errors << QStringLiteral("%1.%2 must be 4 hex digits, e.g. 045e").arg(where, k);
        }
        if (d.value("vendor").toString().isEmpty() && d.value("name").toString().isEmpty())
            m_errors << QStringLiteral("%1: match on vendor (and product) or name").arg(where);
        if (!bases.contains(d.value("base", QStringLiteral("remote")).toString()))
            m_errors << QStringLiteral("%1.base must be xbox, playstation, wii, keyboard or remote").arg(where);
        const QVariantMap glyphs = d.value("glyphs").toMap();
        for (auto it = glyphs.cbegin(); it != glyphs.cend(); ++it) {
            if (!actions.contains(it.key()))
                m_errors << QStringLiteral("%1.glyphs: unknown action '%2'").arg(where, it.key());
            else if (!it.value().toString().startsWith(QLatin1Char('/')))
                m_errors << QStringLiteral("%1.glyphs.%2 must be an absolute path").arg(where, it.key());
            else if (!QFileInfo::exists(it.value().toString()))
                m_errors << QStringLiteral("%1.glyphs.%2: %3 does not exist").arg(where, it.key(), it.value().toString());
        }
    }
}

void Config::validateIdle()
{
    if (m_idle.value("timeout").toInt() <= 0)
        m_errors << QStringLiteral("behavior.idle.timeout must be > 0");
    validateBackground(QStringLiteral("behavior.idle.background"), m_idle.value("background").toMap());
}

void Config::validateBackground(const QString &where, const QVariantMap &bg)
{
    static const QRegularExpression colorRe(QStringLiteral("^#[0-9a-fA-F]{6}$"));
    const QString type = bg.value("type").toString();
    if (!QStringList{"color", "image", "slideshow", "video"}.contains(type))
        m_errors << QStringLiteral("%1.type must be color, image, slideshow or video").arg(where);
    const QString color = bg.value("color").toString();
    if (!color.isEmpty() && !colorRe.match(color).hasMatch())
        m_errors << QStringLiteral("%1.color: invalid colour '%2'").arg(where, color);
    if (!QStringList{"cover", "contain"}.contains(bg.value("fill").toString()))
        m_errors << QStringLiteral("%1.fill must be cover or contain").arg(where);
    const double dim = bg.value("dim").toDouble();
    if (dim < 0 || dim > 1)
        m_errors << QStringLiteral("%1.dim must be in [0, 1]").arg(where);
    const double blur = bg.value("blur").toDouble();
    if (blur < 0 || blur > MaxBlur)
        m_errors << QStringLiteral("%1.blur must be in [0, %2]").arg(where).arg(MaxBlur);
    if (bg.value("interval").toInt() <= 0 || bg.value("fadeMs").toInt() < 0)
        m_errors << QStringLiteral("%1: interval must be > 0 and fadeMs >= 0").arg(where);

    auto checkImage = [this](const QString &where, const QString &path) {
        if (path.startsWith(QLatin1String("builtin:"))) {
            if (!QFileInfo::exists(QStringLiteral(":/backgrounds/%1.svg").arg(path.mid(8)))
                && !QFileInfo::exists(QStringLiteral(":/backgrounds/%1.jpg").arg(path.mid(8))))
                m_errors << QStringLiteral("%1: unknown builtin background '%2'").arg(where, path);
        } else if (!path.startsWith(QLatin1Char('/'))) {
            m_errors << QStringLiteral("%1: '%2' must be an absolute path or builtin:<name>").arg(where, path);
        }
    };
    if (type == QLatin1String("image")) {
        if (bg.value("image").toString().isEmpty())
            m_errors << QStringLiteral("%1.image is required for type image").arg(where);
        else
            checkImage(where + QStringLiteral(".image"), bg.value("image").toString());
    } else if (type == QLatin1String("slideshow")) {
        const QStringList images = bg.value("images").toStringList();
        const QString dir = bg.value("directory").toString();
        if (images.isEmpty() && dir.isEmpty())
            m_errors << QStringLiteral("%1: a slideshow needs images or a directory").arg(where);
        for (const QString &i : images)
            checkImage(where + QStringLiteral(".images"), i);
        if (!dir.isEmpty() && !dir.startsWith(QLatin1Char('/')))
            m_errors << QStringLiteral("%1.directory must be an absolute path").arg(where);
    } else if (type == QLatin1String("video")) {
        const QString video = bg.value("video").toString();
        if (video.isEmpty())
            m_errors << QStringLiteral("%1.video is required for type video").arg(where);
        else if (!video.startsWith(QLatin1Char('/')) && !video.contains(QLatin1String("://")))
            m_errors << QStringLiteral("%1.video must be an absolute path or URL").arg(where);
    }
}

void Config::loadDemoApps()
{
    m_apps.clear();
    AppSpec a;
    a.id = "moonlight";
    a.label = "Game streaming";
    a.description = "Stream games from the PC";
    a.icon = "builtin:stream";
    a.type = "moonlight";
    a.command = {"/bin/true"};
    a.readyAnyWindow = true;
    a.exitOnWindowClosed = true;
    a.whileSuspended = "mute";
    a.exclusive = "game";
    m_apps << a;
    AppSpec w;
    w.id = "wii";
    w.label = "Nintendo Wii";
    w.description = "Wii games";
    w.icon = "builtin:wii";
    w.type = "library";
    w.libraryDirectories = {"/demo/Wii"};
    w.libraryExtensions = {"rvz"};
    w.libraryArguments = {"{file}"};
    w.command = {"/bin/true"};
    w.readyAnyWindow = true;
    w.exitOnWindowClosed = true;
    w.saveSlots = 6;
    w.players = 4;
    w.playersLabel = "Wii Remotes";
    w.saveCommand = {"/bin/true", "save", "{slot}"};
    w.loadCommand = {"/bin/true", "load", "{slot}"};
    w.whileSuspended = "freeze";
    w.exclusive = "game";
    m_apps << w;
    AppSpec b;
    b.id = "android-tv";
    b.label = "Android TV";
    b.description = "Apps and streaming services";
    b.icon = "builtin:android-tv";
    b.command = {"/bin/true"};
    b.systemUnits = {"waydroid-container.service"};
    b.readyAnyWindow = true;
    b.exitOnWindowClosed = true;
    m_apps << b;
    AppSpec f;
    f.id = "photos";
    f.label = "Photos";
    f.description = "Pictures and videos from the NAS";
    f.icon = "builtin:files";
    f.type = "files";
    const QString demoRoot = qEnvironmentVariable("HTL_DEMO_FILES", QStringLiteral("/demo/Files"));
    ShareSpec photos;
    photos.id = "photos";
    photos.label = "Photos";
    photos.path = demoRoot + QStringLiteral("/Photos");
    photos.kind = "local";
    photos.gallery = true;
    photos.patterns = {QStringLiteral("{year}/{year}-{month}-{day} {title}"), QStringLiteral("{year}/{title}")};
    ShareSpec media;
    media.id = "media";
    media.label = "Media";
    media.path = demoRoot + QStringLiteral("/Media");
    media.kind = "smb";
    f.shares = {photos, media};
    m_apps << f;
    AppSpec ap;
    ap.id = "airplay";
    ap.label = "AirPlay";
    ap.description = "From an iPhone or iPad";
    ap.icon = "builtin:cast";
    ap.hidden = true;
    ap.command = {"/bin/true"};
    ap.readyAppId = "uxplay";
    ap.readyWindowOptional = true;
    ap.exitOnWindowClosed = false;
    m_apps << ap;
}

const ShareSpec *Config::share(const QString &appId, const QString &shareId) const
{
    const AppSpec *a = app(appId);
    if (!a)
        return nullptr;
    for (const ShareSpec &s : a->shares)
        if (s.id == shareId)
            return &s;
    return nullptr;
}

const AppSpec *Config::moonlightApp() const
{
    for (const auto &a : m_apps)
        if (a.type == QLatin1String("moonlight"))
            return &a;
    return nullptr;
}

const AppSpec *Config::app(const QString &id) const
{
    for (const auto &a : m_apps)
        if (a.id == id)
            return &a;
    return nullptr;
}

void Config::parseSections(const QJsonArray &sections)
{
    m_sections.clear();
    QSet<QString> ids, placed;
    for (const auto &v : sections) {
        const QJsonObject o = v.toObject();
        Section s;
        s.id = o.value("id").toString();
        s.label = o.value("label").toString();
        s.apps = toStringList(o.value("apps"));
        const QString where = QStringLiteral("sections.%1").arg(s.id.isEmpty() ? QStringLiteral("?") : s.id);
        if (s.id.isEmpty() || ids.contains(s.id))
            m_errors << where + QStringLiteral(": missing or duplicate id");
        ids.insert(s.id);
        if (s.label.isEmpty())
            m_errors << where + QStringLiteral(": empty label");
        for (const QString &app : s.apps) {
            if (!this->app(app))
                m_errors << where + QStringLiteral(": unknown app '%1'").arg(app);
            else if (placed.contains(app))
                m_errors << where + QStringLiteral(": app '%1' is already in another section").arg(app);
            placed.insert(app);
        }
        m_sections << s;
    }
}

QVariantList Config::sections() const
{
    QVariantList out;
    QSet<QString> placed;
    auto indexOf = [this](const QString &id) {
        for (int i = 0; i < m_apps.size(); ++i)
            if (m_apps[i].id == id)
                return i;
        return -1;
    };
    for (const Section &s : m_sections) {
        QVariantList apps;
        for (const QString &id : s.apps) {
            const int i = indexOf(id);
            if (i >= 0 && !placed.contains(id) && !m_apps[i].hidden) {
                apps << i;
                placed.insert(id);
            }
        }
        if (!apps.isEmpty())
            out << QVariantMap{{"id", s.id}, {"label", s.label}, {"apps", apps}};
    }
    QVariantList rest;
    for (int i = 0; i < m_apps.size(); ++i)
        if (!placed.contains(m_apps[i].id) && !m_apps[i].hidden)
            rest << i;
    if (!rest.isEmpty())
        out << QVariantMap{{"id", QStringLiteral("apps")},
                           {"label", m_sections.isEmpty() ? QString() : QStringLiteral("Apps")},
                           {"apps", rest}};
    return out;
}

QVariantList Config::appsVariant() const
{
    QVariantList out;
    for (const auto &a : m_apps)
        out << a.toVariant();
    return out;
}
