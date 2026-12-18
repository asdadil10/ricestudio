#include "backend.h"
#include <QClipboard>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileSystemWatcher>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QRawFont>
#include <QTimer>
#include <cwchar>

int Backend::artworkWidth(QString text) const {
  int widest = 0, column = 0;
  for (char32_t code : text.toUcs4()) {
    if (code == '\n')
      column = 0;
    else
      column += std::max(0, ::wcwidth(code));
    widest = std::max(widest, column);
  }
  return widest;
}

QString Backend::missingGlyphs(QString family, QString text) const {
  QFont font(family);
  font.setStyleStrategy(QFont::NoFontMerging);
  const auto raw = QRawFont::fromFont(font);
  QString missing;
  for (char32_t code : text.left(8192).toUcs4()) {
    if (code <= 32 || raw.supportsCharacter(code))
      continue;
    const auto glyph = QString::fromUcs4(&code, 1);
    if (!missing.contains(glyph))
      missing += glyph;
    if (missing.size() > 24)
      break;
  }
  return missing;
}

void Backend::copyBrief(QString text) {
  QGuiApplication::clipboard()->setText(text);
}

void Backend::workshop(QVariantMap args) {
  if (workshopProcess) {
    scanQueued = true;
    return;
  }
  auto *worker = new QProcess(this);
  workshopProcess = worker;
  auto finish = [this, worker]() {
    if (worker != workshopProcess)
      return;
    workshopProcess = nullptr;
    worker->deleteLater();
    auto data = QJsonDocument::fromJson(worker->readAllStandardOutput())
                    .toVariant()
                    .toMap();
    if (data.isEmpty())
      data["error"] =
          "Workshop worker failed. Check Python and Pillow. " +
          QString::fromUtf8(worker->readAllStandardError()).right(240);
    if (data.contains("watch")) {
      if (!watcher) {
        watcher = new QFileSystemWatcher(this);
        auto *delay = new QTimer(this);
        delay->setSingleShot(true);
        connect(watcher, &QFileSystemWatcher::directoryChanged, delay,
                [delay] { delay->start(180); });
        connect(delay, &QTimer::timeout, this, &Backend::workshopChanged);
      }
      if (!watcher->directories().isEmpty())
        watcher->removePaths(watcher->directories());
      auto paths = data.take("watch").toStringList();
      paths.append(data.take("desktopWatch").toStringList());
      if (!paths.isEmpty())
        watcher->addPaths(paths);
    }
    emit workshopFinished(data);
    if (scanQueued) {
      scanQueued = false;
      emit workshopChanged();
    }
  };
  connect(worker, &QProcess::finished, this, finish);
  connect(worker, &QProcess::errorOccurred, this,
          [finish](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart)
              finish();
          });
  QFile script(":/workshop.py");
  if (!script.open(QIODevice::ReadOnly)) {
    finish();
    return;
  }
  QDir dir(QCoreApplication::applicationDirPath());
  auto skills = dir.absoluteFilePath("../share/ricestudio/skills");
  if (dir.exists("skills"))
    skills = dir.absoluteFilePath("skills");
  if (base != QDir::homePath() + "/.config") {
    auto env = QProcessEnvironment::systemEnvironment();
    env.insert("HOME", base);
    env.insert("XDG_DATA_HOME", base + "/data");
    worker->setProcessEnvironment(env);
  }
  worker->start("python3", {"-I", "-c", QString::fromUtf8(script.readAll()),
                            QDir::cleanPath(skills)});
  worker->write(QJsonDocument::fromVariant(args).toJson());
  worker->closeWriteChannel();
}
