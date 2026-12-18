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
#include <QUrl>
#include <memory>
#include <vector>

Backend::Backend(QString dir, QString themeCommand)
    : command(dir.isEmpty() ? QStandardPaths::findExecutable("omarchy")
                            : themeCommand),
      current(dir.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current"
                            : dir + "/current"),
      base(dir.isEmpty() ? QDir::homePath() + "/.config" : dir) {}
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
  return save(base + "/ricestudio/" + name + ".json",
              QJsonDocument::fromVariant(data).toJson());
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

QString Backend::preview(QVariantMap data, QVariantMap shell,
                         QVariantMap window) {
  if (switching)
    return "Wait for the theme refresh before writing desktop settings.";
  const auto fail = [&](const QString &message) {
    desktopStatus["Desktop"] = "Failed · " + message;
    emit desktopStatusChanged();
    return message;
  };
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
    QString lua = "-- Managed by Rice "
                  "Studio\nhl.config({general={gaps_in=%1,gaps_out=%2,border_"
                  "size=%3},decoration={rounding=%4}})\n";
    lua = lua.arg(n("inner", 0, 20))
              .arg(n("outer", 0, 40))
              .arg(n("border", 0, 6))
              .arg(n("corners", 0, 32));
    if (n("inner", 0, 20) == 3 && n("outer", 0, 40) == 7 &&
        n("border", 0, 6) == 1 && n("corners", 0, 32) == 9)
      lua = "-- Managed by Rice Studio\n";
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
  for (size_t i = 0; i < targets.size(); ++i) {
    auto &target = targets[i];
    if (target.staged->commit())
      continue;
    QString message = target.path + " · " + target.staged->errorString();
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
  for (const auto &target : targets)
    desktopStatus[target.label] = "Written · unconfirmed";
  emit desktopStatusChanged();
  if (!window.isEmpty() && base == QDir::homePath() + "/.config") {
    auto *reload = new QProcess(this);
    const auto revision = ++desktopRevision;
    const auto finish = [this, reload, revision](bool ok) {
      if (reload->property("reported").toBool())
        return;
      reload->setProperty("reported", true);
      if (revision == desktopRevision) {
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
  return {};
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
