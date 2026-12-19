#include "backend.h"
#include "theme.h"
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>
#include <QTemporaryDir>
#include <QUrl>
#include <memory>
#include <vector>

Backend::Backend(QString dir, QString themeCommand)
    : command(dir.isEmpty() ? QStandardPaths::findExecutable("omarchy")
                            : themeCommand),
      current(dir.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current"
                            : dir + "/current"),
      base(dir.isEmpty() ? QDir::homePath() + "/.config" : dir) {
  if (QFile::exists(reloadMarker()))
    desktopStatus["Hyprland"] = "Written · reload failed";
  if (!qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
    recoverDesktop();
}
static bool valid(const QString &name) {
  return QStringList{"live", "saved", "looks", "drafts", "preferences", "components"}
      .contains(name);
}
QVariantMap Backend::read(QString name) const {
  if (!valid(name))
    return {};
  QFile f(base + "/ricestudio/" + name + ".json");
  return f.open(QIODevice::ReadOnly)
             ? QJsonDocument::fromJson(f.readAll()).toVariant().toMap()
             : QVariantMap{};
}
QString Backend::save(QString path, QByteArray content) {
  QFile old(path);
  if (old.open(QIODevice::ReadOnly) && old.readAll() == content)
    return {};
  QSaveFile f(path);
  f.setDirectWriteFallback(false);
  if (!f.open(QIODevice::WriteOnly) || f.write(content) != content.size() ||
      !f.commit())
    return path + " — " + f.errorString();
  return {};
}
QString Backend::write(QString name, QVariantMap data) {
  if (!valid(name))
    return "Unknown profile";
  QDir().mkpath(base + "/ricestudio");
  const auto bytes = QJsonDocument::fromVariant(data).toJson();
  if (name == "saved" && !tracked.isEmpty()) {
    QFile file(journal());
    if (!file.open(QIODevice::ReadOnly))
      return file.errorString();
    auto record = QJsonDocument::fromJson(file.readAll()).object();
    if (record.isEmpty())
      return "Cannot validate desktop preview";
    record["commit"] = QString::fromLatin1(bytes.toBase64());
    const auto error = save(journal(), QJsonDocument(record).toJson());
    if (!error.isEmpty())
      return error;
  }
  return save(base + "/ricestudio/" + name + ".json", bytes);
}
static const QStringList barSections{"left",      "centerBegin", "center",
                                     "centerEnd", "right",       "tray"};
static const QStringList barPositions{"top", "bottom", "left", "right"};
static const QRegularExpression
    sectionHeader(R"(^\s*\[([^\]]+)\]\s*(?:#.*)?$)");
static const QRegularExpression setting(R"(^\s*([a-z-]+)\s*=\s*([^#]*))");

static QJsonDocument readJson(const QString &path) {
  QFile file(path);
  return file.open(QIODevice::ReadOnly)
             ? QJsonDocument::fromJson(file.readAll())
             : QJsonDocument{};
}

static QJsonObject defaultBar() {
  return readJson(qEnvironmentVariable("OMARCHY_PATH", "/usr/share/omarchy") +
                  "/config/omarchy/shell.json")
      .object()["bar"]
      .toObject();
}

QVariantMap Backend::currentBar() const {
  auto bar = defaultBar();
  const auto user =
      readJson(base + "/omarchy/shell.json").object()["bar"].toObject();
  for (auto it = user.begin(); it != user.end(); ++it)
    bar.insert(it.key(), it.value());
  QVariantMap result{
      {"bar.effect", user["background"].toString(
          user.contains("transparent") && !user["transparent"].toBool()
              ? "opaque" : bar["background"].toString("none"))},
      {"bar.position", bar["position"].toString("top")},
      {"bar.layout", QString::fromUtf8(QJsonDocument(bar["layout"].toObject())
                                           .toJson(QJsonDocument::Compact))}};
  for (const auto &path :
       {current + "/theme/shell.toml", base + "/omarchy/shell.toml"}) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
      continue;
    QString section;
    while (!file.atEnd()) {
      const auto line = QString::fromUtf8(file.readLine()).trimmed();
      const auto header = sectionHeader.match(line);
      if (header.hasMatch())
        section = header.captured(1);
      if (section != "bar")
        continue;
      const auto entry = setting.match(line);
      if (!entry.hasMatch())
        continue;
      const auto key = entry.captured(1);
      const auto value = entry.captured(2).trimmed();
      bool ok = false;
      if (key == "size-horizontal" || key == "size-vertical") {
        int size = value.toInt(&ok);
        if (ok)
          result["bar." + key] = size;
      } else if (key == "background-alpha") {
        double alpha = value.toDouble(&ok);
        if (ok)
          result["bar." + key] = qRound(100 * alpha);
      } else if (key == "scale-with-font" &&
                 (value == "true" || value == "false")) {
        result["bar." + key] = value == "true";
      }
    }
  }
  if (bar["background"] == "opaque" && bar["riceStudioGlass"].toBool())
    result["bar.effect"] = "glassy";
  else if (result["bar.effect"] == "glassy")
    result["bar.background-alpha"] = qMin(35, result.value("bar.background-alpha", 35).toInt());
  return result;
}

bool Backend::inspect(const QString &path, Snapshot &result) {
  QFileInfo info(path);
  if (info.isSymLink() || (info.exists() && !info.isFile()))
    return false;
  result = {};
  if (!info.exists())
    return true;
  QFile file(path);
  if (!file.open(QIODevice::ReadOnly))
    return false;
  result = {true, file.readAll()};
  return file.error() == QFileDevice::NoError;
}

void Backend::finishPreview() {
  if (QFile::exists(journal()) && !QFile::remove(journal()))
    blocked = "Cannot clear " + journal();
  tracked.clear();
  reviewed.clear();
  recovered.clear();
}

void Backend::recoverDesktop() {
  Snapshot raw;
  blocked = "Cannot verify recovery file · " + journal();
  if (!inspect(journal(), raw))
    return;
  if (!raw.exists) {
    blocked.clear();
    return;
  }
  const auto record = QJsonDocument::fromJson(raw.bytes).object();
  const auto files = record["files"].toObject();
  if (record["version"].toInt() != 1 || !record["draft"].isObject() ||
      !files.contains("ricestudio/live.json"))
    return;
  const QStringList allowed{"hypr/rice-studio.lua", "omarchy/shell.json",
                            "omarchy/shell.toml", "ricestudio/live.json"};
  const auto decode = [](QJsonValue value, Snapshot &out) {
    if (value.isNull())
      return true;
    if (!value.isString())
      return false;
    auto encoded = value.toString().toLatin1();
    out = {true, QByteArray::fromBase64(encoded)};
    return out.bytes.toBase64() == encoded;
  };
  QMap<QString, PreviewFile> pending;
  for (auto it = files.begin(); it != files.end(); ++it) {
    const auto row = it.value().toArray();
    Snapshot original, previous, intended, currentFile;
    if (!allowed.contains(it.key()) || row.size() != 3 ||
        !decode(row[0], original) || !decode(row[1], previous) ||
        !decode(row[2], intended) || !intended.exists)
      return;
    const auto path = base + "/" + it.key();
    if (inspect(path, currentFile) &&
        (currentFile == previous || currentFile == original))
      intended = currentFile;
    pending.insert(path, {original, intended});
  }
  if (record.contains("commit")) {
    Snapshot expected, actual;
    if (!decode(record["commit"], expected) || !expected.exists ||
        !inspect(base + "/ricestudio/saved.json", actual))
      return;
    if (actual == expected) {
      blocked.clear();
      finishPreview();
      return;
    }
  }
  blocked.clear();
  tracked = pending;
  recovered = record["draft"].toObject().toVariantMap();
  if (!previewConflicts().isEmpty())
    return;
  const auto draft = recovered;
  const auto error = restorePreview();
  recovered = draft;
  if (!error.isEmpty())
    blocked = error;
}

QStringList Backend::previewConflicts() {
  if (!blocked.isEmpty())
    return {blocked};
  reviewed.clear();
  QStringList conflicts;
  for (auto it = tracked.cbegin(); it != tracked.cend(); ++it) {
    Snapshot current;
    if (!inspect(it.key(), current)) {
      conflicts << it.key();
    } else if (!(current == it->written)) {
      conflicts << it.key();
      reviewed.insert(it.key(), current);
    }
  }
  return conflicts;
}

// User explicitly chose to discard the entire preview. Never authorize a
// different version of a file from the one shown for review.
QString Backend::restorePreview() {
  if (!blocked.isEmpty())
    return blocked;
  QMap<QString, Snapshot> before;
  for (auto it = tracked.cbegin(); it != tracked.cend(); ++it) {
    Snapshot current;
    if (!inspect(it.key(), current) ||
        !(current == reviewed.value(it.key(), it->written)))
      return "Review changes again · " + it.key();
    before.insert(it.key(), current);
  }
  QTemporaryDir backup(base + "/ricestudio/external-XXXXXX");
  if (!backup.isValid())
    return backup.errorString();
  backup.setAutoRemove(reviewed.isEmpty());
  for (auto it = reviewed.cbegin(); it != reviewed.cend(); ++it) {
    if (!it->exists)
      continue;
    const auto error = save(backup.filePath(QFileInfo(it.key()).fileName()), it->bytes);
    if (!error.isEmpty())
      return error;
  }
  const auto replace = [this](const QString &path, const Snapshot &snapshot) {
    if (snapshot.exists)
      return save(path, snapshot.bytes);
    return QFile::remove(path) ? QString{} : "Cannot remove " + path;
  };
  const bool windows = tracked.contains(base + "/hypr/rice-studio.lua");
  if (windows && base == QDir::homePath() + "/.config") {
    const auto error = save(reloadMarker(), "pending");
    if (!error.isEmpty())
      return error;
  }
  QStringList restored;
  for (auto it = tracked.cbegin(); it != tracked.cend(); ++it) {
    const auto path = it.key();
    if (before[path] == it->original)
      continue;
    Snapshot current;
    QString error = inspect(path, current) && current == before[path]
                        ? replace(path, it->original)
                        : "Review changes again · " + path;
    if (!error.isEmpty()) {
      for (const auto &done : restored) {
        if (!inspect(done, current) || !(current == tracked[done].original) ||
            !replace(done, before[done]).isEmpty())
          error += " · rollback failed for " + done;
      }
      return error;
    }
    restored.prepend(path);
  }
  finishPreview();
  desktopStatus.remove("Desktop");
  if (!backup.autoRemove())
    desktopStatus["Backup"] = backup.path();
  emit desktopStatusChanged();
  if (windows && base == QDir::homePath() + "/.config")
    reloadHyprland();
  return {};
}

QString Backend::preview(QVariantMap data, QVariantMap shell,
                         QVariantMap window) {
  if (switching)
    return "Wait for the theme refresh before writing desktop settings.";
  const auto fail = [&](const QString &message) {
    desktopStatus["Desktop"] = "Failed · " + message;
    emit desktopStatusChanged();
    return message;
  };
  const auto conflicts = previewConflicts();
  if (!conflicts.isEmpty())
    return fail("Changed externally · " + conflicts.join(", "));
  struct Target {
    QString label, path;
    QByteArray contents, previous;
    bool existed = false;
    std::unique_ptr<QSaveFile> staged;
  };
  std::vector<Target> targets;
  const auto stage = [&](QString label, QString path,
                         QByteArray contents) -> QString {
    QFileInfo info(path);
    if (info.isSymLink() || (info.exists() && !info.isFile()))
      return "Cannot replace " + path;
    QFile old(path);
    QByteArray previous;
    if (info.exists()) {
      if (!old.open(QIODevice::ReadOnly))
        return old.errorString();
      previous = old.readAll();
      if (old.error() != QFileDevice::NoError)
        return old.errorString();
    }
    auto file = std::make_unique<QSaveFile>(path);
    if (!file->open(QIODevice::WriteOnly) ||
        file->write(contents) != contents.size())
      return path + " · " + file->errorString();
    targets.push_back(
        {label, path, contents, previous, info.exists(), std::move(file)});
    return {};
  };
  const auto expectedLayout = shell.take("bar.expected-layout");
  const bool updatePosition = shell.contains("bar.position");
  const bool updateLayout = shell.contains("bar.layout");
  const bool updateEffect = shell.contains("bar.effect");
  if (updatePosition || updateLayout || updateEffect) {
    const auto path = base + "/omarchy/shell.json";
    const auto document = readJson(path);
    if (QFileInfo::exists(path) && !document.isObject())
      return fail("Cannot read the Omarchy shell configuration");
    auto root = document.object();
    auto bar = root["bar"].toObject();
    if (updateEffect) {
      const auto effect = shell.take("bar.effect").toString();
      if (effect != "none" && effect != "glassy" && effect != "opaque")
        return fail("Invalid bar background");
      const bool extended = effect == "glassy" && shell.value("bar.background-alpha").toInt() > 35;
      bar["background"] = extended ? "opaque" : effect;
      if (extended)
        bar["riceStudioGlass"] = true;
      else
        bar.remove("riceStudioGlass");
      bar.remove("transparent");
    }
    if (updatePosition) {
      const auto position = shell.take("bar.position").toString();
      if (!barPositions.contains(position))
        return fail("Invalid bar position");
      bar["position"] = position;
    }
    if (updateLayout) {
      const auto layoutDocument =
          QJsonDocument::fromJson(shell.take("bar.layout").toString().toUtf8());
      if (!layoutDocument.isObject())
        return fail("Invalid widget layout");
      auto layout = bar.contains("layout") ? bar["layout"].toObject()
                                           : defaultBar()["layout"].toObject();
      if (expectedLayout.isValid()) {
        const auto expected =
            QJsonDocument::fromJson(expectedLayout.toString().toUtf8())
                .object();
        for (const auto &zone : barSections) {
          if (layout[zone].toArray() != expected[zone].toArray())
            return fail("The widget layout changed outside Rice Studio. Reopen "
                        "the editor to load it.");
        }
      }
      const auto edited = layoutDocument.object();
      for (const auto &zone : barSections) {
        if (edited.contains(zone) && !edited[zone].isArray())
          return fail("Invalid widgets in " + zone);
        const auto widgets = edited[zone].toArray();
        for (const auto &widget : widgets) {
          const auto id = widget.isString()
                              ? widget.toString()
                              : widget.toObject()["id"].toString();
          if (id.isEmpty())
            return fail("Widget is missing an identifier");
        }
        layout[zone] = widgets;
      }
      bar["layout"] = layout;
    }
    root["bar"] = bar;
    const auto error = stage("Bar layout", path, QJsonDocument(root).toJson());
    if (!error.isEmpty())
      return fail(error);
  }
  if (!shell.isEmpty()) {
    QMap<QString, QString> values;
    for (auto it = shell.cbegin(); it != shell.cend(); ++it) {
      if (it.key() == "bar.size-horizontal" || it.key() == "bar.size-vertical")
        values[it.key().mid(4)] =
            QString::number(qBound(24, it.value().toInt(), 48));
      else if (it.key() == "bar.background-alpha")
        values["background-alpha"] =
            QString::number(qBound(0, it.value().toInt(), 100) / 100.0);
      else if (it.key() == "bar.scale-with-font")
        values["scale-with-font"] = it.value().toBool() ? "true" : "false";
      else
        return fail("Unsupported bar setting " + it.key());
    }
    QFile file(base + "/omarchy/shell.toml");
    QStringList lines;
    if (file.exists()) {
      if (!file.open(QIODevice::ReadOnly))
        return fail(file.errorString());
      lines = QString::fromUtf8(file.readAll()).split('\n');
    }
    int barHeader = -1;
    bool inBar = false;
    for (int i = 0; i < lines.size(); ++i) {
      auto &line = lines[i];
      const auto header = sectionHeader.match(line);
      if (header.hasMatch()) {
        inBar = header.captured(1) == "bar";
        if (inBar)
          barHeader = i;
        continue;
      }
      if (!inBar)
        continue;
      const auto key = setting.match(line).captured(1);
      if (values.contains(key))
        line = key + " = " + values.take(key) +
               (line.contains('#') ? " #" + line.section('#', 1) : QString{});
    }
    if (!values.isEmpty()) {
      if (barHeader < 0) {
        if (!lines.isEmpty() && !lines.last().isEmpty())
          lines.append(QString{});
        barHeader = lines.size();
        lines.append("[bar]");
      }
      for (auto it = values.cbegin(); it != values.cend(); ++it)
        lines.insert(++barHeader, it.key() + " = " + it.value());
    }
    const auto error =
        stage("Bar appearance", file.fileName(),
              lines.join('\n').toUtf8() + (lines.last().isEmpty() ? "" : "\n"));
    if (!error.isEmpty())
      return fail(error);
  }
  if (!window.isEmpty()) {
    auto n = [&](QString k, int min, int max) {
      return qBound(min, window.value(k).toInt(), max);
    };
    const auto owned = window.contains("_ownedGeometry")
                           ? window.value("_ownedGeometry").toStringList()
                           : window.keys();
    QStringList general, sections;
    for (const QString &key : {QStringLiteral("inner"), QStringLiteral("outer")}) {
      if (!owned.contains(key))
        continue;
      const auto parts = window.value(key).toString().split(' ');
      if (parts.size() != 1 && parts.size() != 4)
        return fail("Invalid gap count for " + key);
      QStringList sides;
      for (const auto &part : parts) {
        bool ok;
        const int gap = part.toInt(&ok);
        if (!ok || gap < 0)
          return fail("Invalid gap value for " + key);
        sides << QString::number(gap);
      }
      general << (key == "inner" ? QStringLiteral("gaps_in=") : QStringLiteral("gaps_out=")) +
          (sides.size() == 1 ? sides.first() :
           QStringLiteral("{top=%1,right=%2,bottom=%3,left=%4}")
               .arg(sides[0], sides[1], sides[2], sides[3]));
    }
    if (owned.contains("border"))
      general << "border_size=" + QString::number(n("border", 0, 6));
    if (!general.isEmpty())
      sections << "general={" + general.join(",") + "}";
    QStringList decoration;
    if (owned.contains("corners"))
      decoration << "rounding=" + QString::number(n("corners", 0, 32));
    if (owned.contains("roundingPower")) {
      const double power = window.value("roundingPower").toDouble();
      if (!(power >= 1 && power <= 10))
        return fail("Invalid rounding power");
      decoration << "rounding_power=" + QString::number(power);
    }
    if (!decoration.isEmpty())
      sections << "decoration={" + decoration.join(",") + "}";
    QString lua = "-- Managed by Rice Studio\n";
    if (!sections.isEmpty())
      lua += "hl.config({" + sections.join(",") + "})\n";
    if (window.value("bar.effect") == "glassy" && window.value("bar.background-alpha").toInt() > 35) {
      if (window.value("blur.mode", "System") == "System")
        lua += "hl.config({decoration={blur={enabled=true}}})\n";
      lua += "hl.layer_rule({match={namespace=\"^omarchy-bar$\"},blur=true,ignore_alpha=0.3})\n";
    }
    // System mode omits the section so earlier desktop rules still apply.
    for (const QString &effect : {QStringLiteral("blur"), QStringLiteral("shadow"),
                                  QStringLiteral("glow")}) {
      const QString prefix = effect + ".";
      const auto mode = window.value(prefix + "mode", "System").toString();
      if (mode == "System")
        continue;
      if (mode != "On" && mode != "Off")
        return fail("Invalid effect mode");
      const auto flag = [&](const QString &key) {
        return window.value(prefix + key).toBool() ? "true" : "false";
      };
      QStringList options{mode == "On" ? "enabled=true" : "enabled=false"};
      if (mode == "On" && effect == "blur") {
        const QStringList variants{"Kawase", "Frost", "Ripple", "Drops", "Water",
                                   "Fluid jar", "Prism", "Heat shimmer", "Acrylic",
                                   "Aurora", "Haze"};
        const int variant = variants.indexOf(window.value("blur.variant").toString());
        if (variant < 0)
          return fail("Invalid blur style");
        options << "variant=" + QString::number(variant)
                << "size=" + QString::number(n("blur.size", 1, 100))
                << "passes=" + QString::number(n("blur.passes", 1, 10))
                << QString("popups=%1").arg(flag("popups"));
        for (const QString &key : QStringList{"brightness", "contrast", "vibrancy", "noise"}) {
          const int maximum = key == "brightness" || key == "contrast" ? 200 : 100;
          options << key + "=" + QString::number(n(prefix + key, 0, maximum) / 100.0);
        }
      } else if (mode == "On") {
        const auto source = effect == "glow" ? window.value("glow.source", "Custom").toString()
                                             : QStringLiteral("Custom");
        if (source != "Custom" && source != "System accent" && source != "Border")
          return fail("Invalid glow color source");
        const auto key = source == "Custom" ? prefix + "color"
                         : source == "Border" ? QStringLiteral("edgeColor") : QStringLiteral("accent");
        const auto color = window.value(key).toString();
        static const QRegularExpression rgb("^#[0-9a-fA-F]{6}$");
        if (!rgb.match(color).hasMatch())
          return fail("Invalid effect color");
        const auto alpha = QString("%1").arg(qRound(n(prefix + "opacity", 0, 100) * 255.0 / 100),
                                              2, 16, QChar('0'));
        if (source == "Custom") {
          options << QString("color=\"rgba(%1%2)\"").arg(color.mid(1), alpha);
        } else {
          // Resolve the role on every compositor reload, including theme switches
          // while Rice Studio is closed. Fall back to the last preview color.
          const auto role = source == "Border" ? "muted" : "accent";
          lua += QString(R"lua(local glowColor = "%1"
local palette = io.open(os.getenv("HOME") .. "/.local/state/omarchy/current/theme/colors.toml", "r")
if palette then
  for line in palette:lines() do
    local hex = line:match([[^%s*%2%s*=%s*["']?#(%x%x%x%x%x%x)["']?%s*]])
    if hex then glowColor = hex break end
  end
  palette:close()
end
)lua").arg(color.mid(1), role);
          options << QString("color=\"rgba(\" .. glowColor .. \"%1)\"").arg(alpha);
        }
        options << "range=" + QString::number(n(prefix + "range", 1, 100))
                << "render_power=" + QString::number(n(prefix + "power", 1, 4));
        if (effect == "shadow") {
          options << QString("offset={%1,%2}").arg(n("shadow.x", -60, 60)).arg(n("shadow.y", -60, 60))
                  << QString("sharp=%1").arg(flag("sharp"));
        }
      }
      lua += QString("hl.config({decoration={%1={%2}}})\n").arg(effect, options.join(','));
    }
    const auto anim = [&](QString leaf, int duration, QString style) {
      if ((leaf == "windowsIn" && duration == 320 && style == "popin 90%") ||
          (leaf == "windowsOut" && duration == 170) ||
          (leaf == "workspaces" && duration == 380 && style == "slidefade 32%"))
        return;
      lua += "hl.animation({leaf=\"" + leaf +
             "\",enabled=" + (duration ? "true" : "false") +
             ",speed=" + QString::number(qMax(10, duration) / 100.0) +
             ",bezier=\"easeOutQuint\",style=\"" + style + "\"})\n";
    };
    anim("windowsIn", n("enter", 0, 650),
         "popin " + QString::number(n("zoom", 70, 100)) + "%");
    anim("windowsOut", n("exit", 0, 500), "popin 95%");
    anim("workspaces", n("travel", 0, 700),
         QString(window.value("axis") == "Vertical" ? "slidefadevert "
                                                    : "slidefade ") +
             QString::number(n("distance", 0, 100)) + "%");
    auto err = stage("Hyprland", base + "/hypr/rice-studio.lua", lua.toUtf8());
    if (!err.isEmpty())
      return fail(err);
  }
  data.insert("show", false);
  if (!QDir().mkpath(base + "/ricestudio"))
    return fail("Cannot create the Rice Studio configuration directory");
  const auto error = stage("Workspace settings", base + "/ricestudio/live.json",
                           QJsonDocument::fromVariant(data).toJson());
  if (!error.isEmpty())
    return fail(error);
  const auto changed = previewConflicts();
  if (!changed.isEmpty())
    return fail("Changed externally · " + changed.join(", "));
  for (const auto &target : targets) {
    Snapshot current;
    if (!inspect(target.path, current) ||
        !(current == Snapshot{target.existed, target.previous}))
      return fail("Changed while preparing preview · " + target.path);
  }
  // Persist the whole batch before the first rename, including files
  // touched by earlier edits but absent from this particular update.
  const auto encode = [](const Snapshot &snapshot) {
    return snapshot.exists ? QJsonValue(QString::fromLatin1(snapshot.bytes.toBase64()))
                           : QJsonValue(QJsonValue::Null);
  };
  QJsonObject files;
  for (auto it = tracked.cbegin(); it != tracked.cend(); ++it)
    files[it.key().mid(base.size() + 1)] = QJsonArray{
        encode(it->original), encode(it->written), encode(it->written)};
  for (const auto &target : targets) {
    const Snapshot previous{target.existed, target.previous};
    const Snapshot original = tracked.contains(target.path)
                                  ? tracked.value(target.path).original : previous;
    files[target.path.mid(base.size() + 1)] = QJsonArray{
        encode(original), encode(previous), encode({true, target.contents})};
  }
  const QJsonObject record{{"version", 1}, {"files", files},
                           {"draft", QJsonObject::fromVariantMap(data)}};
  const auto journalError = save(journal(), QJsonDocument(record).toJson());
  if (!journalError.isEmpty())
    return fail(journalError);
  if (!window.isEmpty() && base == QDir::homePath() + "/.config") {
    const auto markerError = save(reloadMarker(), "pending");
    if (!markerError.isEmpty())
      return fail(markerError);
  }
  for (size_t i = 0; i < targets.size(); ++i) {
    auto &target = targets[i];
    Snapshot current;
    const bool unchanged = inspect(target.path, current) &&
                           current == Snapshot{target.existed, target.previous};
    if (unchanged && target.staged->commit())
      continue;
    QString message = target.path + " · " +
                      (unchanged ? target.staged->errorString()
                                 : "Changed while committing preview");
    while (i > 0) {
      const auto &previous = targets[--i];
      QFile currentFile(previous.path);
      if (!currentFile.open(QIODevice::ReadOnly) ||
          currentFile.readAll() != previous.contents) {
        message += " · rollback skipped for changed " + previous.label;
        continue;
      }
      currentFile.close();
      if (previous.existed ? !save(previous.path, previous.previous).isEmpty()
                           : !QFile::remove(previous.path))
        message += " · rollback failed for " + previous.label;
    }
    return fail(message);
  }
  desktopStatus.remove("Desktop");
  for (const auto &target : targets) {
    if (!tracked.contains(target.path))
      tracked[target.path].original = {target.existed, target.previous};
    tracked[target.path].written = {true, target.contents};
    desktopStatus[target.label] = "Written · unconfirmed";
  }
  emit desktopStatusChanged();
  if (!window.isEmpty() && base == QDir::homePath() + "/.config")
    reloadHyprland();
  return {};
}

static const QMap<QString, QString> geometryOptions{
    {"inner", "general:gaps_in"}, {"outer", "general:gaps_out"},
    {"border", "general:border_size"}, {"corners", "decoration:rounding"},
    {"roundingPower", "decoration:rounding_power"}};

QStringList Backend::geometryOwnership() const {
  const auto stored = read("saved");
  if (stored.contains("_ownedGeometry"))
    return stored.value("_ownedGeometry").toStringList();
  // Old profiles saved every field. Only migrate assignments actually
  // present in the managed file, never infer ownership from defaults.
  QFile file(base + "/hypr/rice-studio.lua");
  if (!file.open(QIODevice::ReadOnly))
    return {};
  const QString lua = QString::fromUtf8(file.readAll());
  QStringList result;
  for (auto it = geometryOptions.cbegin(); it != geometryOptions.cend(); ++it) {
    const auto key = it.value().section(':', 1);
    if (stored.contains(it.key()) &&
        QRegularExpression("\\b" + key + "\\s*=").match(lua).hasMatch())
      result << it.key();
  }
  return result;
}

// The batch returns one JSON object followed by the animation and curve arrays.
static QVariantMap readMotion(const QByteArray &reply) {
  const auto split = reply.indexOf('[');
  if (split < 0)
    return {};
  const auto option = QJsonDocument::fromJson(reply.left(split)).object();
  if (!option["bool"].toBool(option["int"].toInt() != 0))
    return {};
  const auto data = QJsonDocument::fromJson(reply.mid(split)).array();
  if (data.size() != 2)
    return {};
  QMap<QString, QVariantList> curves;
  for (const auto &value : data[1].toArray()) {
    const auto curve = value.toObject();
    if (curve["X0"].isDouble() && curve["Y0"].isDouble() &&
        curve["X1"].isDouble() && curve["Y1"].isDouble())
      curves.insert(curve["name"].toString(), {curve["X0"].toDouble(), curve["Y0"].toDouble(),
                                              curve["X1"].toDouble(), curve["Y1"].toDouble(), 1., 1.});
  }
  QVariantMap profiles;
  for (const auto &value : data[0].toArray()) {
    const auto leaf = value.toObject();
    if (!leaf["overridden"].toBool())
      continue;
    const auto points = curves.value(leaf["bezier"].toString());
    const auto duration = qRound(leaf["speed"].toDouble() * 100);
    // An explicitly disabled leaf must not inherit motion from its parent.
    QVariantMap profile;
    if (leaf["enabled"].toBool() && duration > 0 && !points.isEmpty())
      profile = {{"duration", duration}, {"points", points}};
    profiles.insert(leaf["name"].toString(), profile);
  }
  return profiles;
}

void Backend::refreshMotion(unsigned revision) {
  auto *query = new QProcess(this);
  const auto finish = [this, query, revision](bool ok) {
    query->deleteLater();
    if (revision != geometryRevision)
      return;
    const auto profiles = ok ? readMotion(query->readAllStandardOutput()) : QVariantMap{};
    if (motionProfiles != profiles) {
      motionProfiles = profiles;
      emit motionProfilesChanged();
    }
  };
  connect(query, &QProcess::finished, this, [finish](int code, QProcess::ExitStatus status) {
    finish(code == 0 && status == QProcess::NormalExit);
  });
  connect(query, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError error) {
    if (error == QProcess::FailedToStart)
      finish(false);
  });
  QTimer::singleShot(750, query, &QProcess::kill);
  query->start("hyprctl", {"--batch", "j/getoption animations:enabled ; j/animations"});
}

void Backend::refreshGeometry() {
  if (base != QDir::homePath() + "/.config" ||
      qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE") ||
      qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
    return;
  const auto revision = ++geometryRevision;
  refreshMotion(revision);
  struct Batch { QVariantMap values; qsizetype remaining = geometryOptions.size(); };
  auto batch = std::make_shared<Batch>();
  for (auto it = geometryOptions.cbegin(); it != geometryOptions.cend(); ++it) {
    auto *query = new QProcess(this);
    const auto finish = [this, query, batch, revision, key = it.key()](bool ok) {
      if (query->property("reported").toBool())
        return;
      query->setProperty("reported", true);
      query->deleteLater();
      if (revision != geometryRevision)
        return;
      if (ok) {
        const auto json = QJsonDocument::fromJson(query->readAllStandardOutput()).object();
        if (key == "roundingPower") {
          const double power = json["float"].toDouble();
          if (power >= 1 && power <= 10)
            batch->values[key] = power;
        } else if (json["int"].toInt(-1) >= 0) {
          batch->values[key] = json["int"].toInt();
        } else if (key == "inner" || key == "outer") {
          const auto css = json["css"].toString(json["custom"].toString());
          auto sides = css.split(QRegularExpression("[,\\s]+"), Qt::SkipEmptyParts);
          if (!sides.isEmpty() && sides.size() <= 4) {
            bool valid = true;
            for (auto &side : sides) {
              bool parsed;
              const int gap = side.toInt(&parsed);
              valid &= parsed && gap >= 0;
              side = QString::number(gap);
            }
            // Expand CSS shorthand in top, right, bottom, left order.
            if (sides.size() == 2)
              sides << sides.first();
            if (sides.size() == 3)
              sides << sides[1];
            if (valid)
              batch->values[key] = sides.count(sides.first()) == sides.size()
                  ? QVariant(sides.first().toInt()) : QVariant(sides.join(' '));
          }
        }
      }
      if (--batch->remaining == 0)
        emit geometryRead(batch->values);
    };
    connect(query, &QProcess::finished, this, [finish](int code, QProcess::ExitStatus status) {
      finish(code == 0 && status == QProcess::NormalExit);
    });
    connect(query, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError error) {
      if (error == QProcess::FailedToStart)
        finish(false);
    });
    QTimer::singleShot(750, query, &QProcess::kill);
    query->start("hyprctl", {"-j", "getoption", it.value()});
  }
}

void Backend::retryReload() {
  if (desktopStatus.value("Hyprland") == "Written · reload failed")
    reloadHyprland();
}

void Backend::reloadHyprland() {
  ++geometryRevision;
  desktopStatus["Hyprland"] = "Reloading";
  emit desktopStatusChanged();
  auto *reload = new QProcess(this);
  const auto revision = ++desktopRevision;
  const auto finish = [this, reload, revision](bool ok) {
    if (reload->property("reported").toBool())
      return;
    reload->setProperty("reported", true);
    if (revision == desktopRevision) {
      if (ok) {
        QFile::remove(reloadMarker());
        refreshGeometry();
      }
      desktopStatus["Hyprland"] =
          ok ? "Reload accepted" : "Written · reload failed";
      emit desktopStatusChanged();
    }
    reload->deleteLater();
  };
  connect(reload, &QProcess::finished, this,
          [finish](int code, QProcess::ExitStatus status) {
            finish(code == 0 && status == QProcess::NormalExit);
          });
  connect(reload, &QProcess::errorOccurred, this,
          [finish](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart)
              finish(false);
          });
  QTimer::singleShot(2500, reload, [reload] {
    if (reload->state() != QProcess::NotRunning)
      reload->kill();
  });
  // Visual overrides never change outputs. Preserve the live monitor layout
  // and fractional scale, even if another tool has different saved rules.
  reload->start("hyprctl", {"reload", "config-only"});
}

static QByteArray contents(const QString &path) {
  QFile file(path);
  return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray{};
}

static QString stockRoot() {
  return qEnvironmentVariable("OMARCHY_PATH", "/usr/share/omarchy") + "/themes";
}

QVariantMap Backend::themeInfo(QString slug, bool active) const {
  if (slug.isEmpty() || slug.startsWith('.') || slug.contains('/'))
    return {};
  const auto personal = base + "/omarchy/themes/" + slug;
  const auto stock = stockRoot() + "/" + slug;
  const auto path = (active ? current + "/theme"
                     : QFileInfo::exists(personal + "/colors.toml") ? personal
                                                                    : stock) +
                    "/colors.toml";
  const auto palette = Theme::readThemeColors(path);
  if (palette.colors.isEmpty())
    return {};
  QVariantMap colors;
  for (auto it = palette.colors.cbegin(); it != palette.colors.cend(); ++it)
    colors.insert(it.key(), it.value().name());
  const auto record =
      QJsonDocument::fromJson(
          contents(base + "/ricestudio/themes/" + slug + ".json"))
          .object();
  const auto hidden = QJsonDocument::fromJson(
      contents(base + "/ricestudio/wallpapers/" + slug + ".json")).object();
  QVariantMap result{{"slug", slug},
                     {"wallpapersEdited", !hidden.isEmpty()},
                     {"colors", colors},
                     {"light", palette.light},
                     {"custom", !record.isEmpty()}};
  if (active) {
    const auto pending = QJsonDocument::fromJson(
        contents(base + "/ricestudio/preview.json")).object();
    if (pending["slug"].toString() == slug && !pending["draft"].toObject().isEmpty())
      result["interruptedDraft"] = pending["draft"].toObject().toVariantMap();
    result["generation"] =
        QString::fromUtf8(contents(current + "/theme.generation").trimmed());
    const auto written = record["written"].toObject()["colors.toml"].toString();
    if (!written.isEmpty() &&
        QByteArray::fromBase64(written.toLatin1()) == contents(path))
      result["inputs"] = record["inputs"].toObject().toVariantMap();
    const QFileInfo background(current + "/background");
    if (background.isFile()) {
      auto url = QUrl::fromLocalFile(background.canonicalFilePath());
      url.setFragment(QString::number(background.lastModified().toMSecsSinceEpoch()));
      result["image"] = url;
    }
    result["bundledCode"] = QFileInfo::exists(current + "/theme/vscode.json");
  } else {
    const auto extras = base + "/omarchy/backgrounds/" + slug;
    for (const auto &root : {extras, personal + "/backgrounds", stock + "/backgrounds"}) {
      QDir dir(root);
      const auto files = dir.entryList({"*.webp", "*.jpg", "*.jpeg", "*.png"},
                                       QDir::Files, QDir::Name);
      for (const auto &file : files) {
        if (root != extras && hidden.contains(file))
          continue;
        result["image"] = QUrl::fromLocalFile(dir.filePath(file));
        break;
      }
      if (result.contains("image"))
        break;
    }
  }
  return result;
}

QVariantMap Backend::currentTheme() const {
  return themeInfo(
      QString::fromUtf8(contents(current + "/theme.name").trimmed()), true);
}

QVariantList Backend::installedThemes() const {
  QVariantList themes;
  QProcess list;
  if (base == QDir::homePath() + "/.config" && !command.isEmpty()) {
    list.start(command, {"theme", "list", "--folders"});
    if (list.waitForFinished(2500) && list.exitCode() == 0) {
      for (const auto &slug : QString::fromUtf8(list.readAllStandardOutput())
                                  .split('\n', Qt::SkipEmptyParts)) {
        auto info = themeInfo(slug, false);
        if (!info.isEmpty())
          themes.append(info);
      }
      return themes;
    }
  }
  for (const auto &slug : QDir(base + "/omarchy/themes")
                              .entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
    auto info = themeInfo(slug, false);
    if (!info.isEmpty())
      themes.append(info);
  }
  return themes;
}

bool Backend::recoveryNeeded() const {
  return QFileInfo::exists(base + "/ricestudio/preview.json");
}

QString Backend::changeTheme(QString action, QString slug, QVariantMap colors,
                             QVariantMap inputs) {
  if (switching)
    return "Theme change in progress";
  if (command.isEmpty() || slug.isEmpty())
    return "No active Omarchy theme";
  const auto worker = QString::fromUtf8(contents(":/theme_worker.py"));
  if (worker.isEmpty())
    return "Missing theme worker";
  auto *process = new QProcess(this);
  switching = true;
  themeProcess = process;
  connect(process, &QProcess::errorOccurred, this,
          [this, process](QProcess::ProcessError e) {
            if (e == QProcess::FailedToStart) {
              switching = false;
              themeProcess = nullptr;
              process->deleteLater();
              emit themeFinished(process->errorString(), {});
            }
          });
  connect(process, &QProcess::finished, this,
          [this, process](int code, QProcess::ExitStatus status) {
            switching = false;
            themeProcess = nullptr;
            const auto detail =
                QString::fromUtf8(process->readAllStandardOutput()).trimmed();
            auto error =
                QString::fromUtf8(process->readAllStandardError()).trimmed();
            process->deleteLater();
            if (code || status != QProcess::NormalExit)
              emit themeFinished(error.isEmpty() ? "Theme change interrupted"
                                                 : error.right(400),
                                 {});
            else
              emit themeFinished({}, detail);
          });
  process->start("python3", {"-I", "-c", worker, base, current, command});
  process->write(
      QJsonDocument(QJsonObject::fromVariantMap({{"action", action},
                                                 {"slug", slug},
                                                 {"colors", colors},
                                                 {"inputs", inputs}}))
          .toJson());
  process->closeWriteChannel();
  return {};
}

void Backend::cancelTheme() {
  if (themeProcess)
    themeProcess->terminate();
}
