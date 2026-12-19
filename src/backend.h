#pragma once
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QVariantMap>
class QFileSystemWatcher;
class Backend : public QObject {
  Q_OBJECT
  Q_PROPERTY(QVariantMap motionProfiles MEMBER motionProfiles NOTIFY motionProfilesChanged)
  Q_PROPERTY(QVariantMap desktopStatus MEMBER desktopStatus NOTIFY
                 desktopStatusChanged)
public:
  explicit Backend(QString dir = {}, QString themeCommand = {});
  Q_INVOKABLE QString changeTheme(QString action, QString slug,
                                  QVariantMap colors, QVariantMap inputs);
  Q_INVOKABLE QVariantMap currentTheme() const;
  Q_INVOKABLE QStringList geometryOwnership() const;
  Q_INVOKABLE void refreshGeometry();
  Q_INVOKABLE QVariantMap currentBar() const;
  Q_INVOKABLE QVariantList installedThemes() const;
  Q_INVOKABLE void cancelTheme();
  Q_INVOKABLE void retryReload();
  Q_INVOKABLE QStringList previewConflicts();
  Q_INVOKABLE QString restorePreview();
  Q_INVOKABLE void finishPreview();
  Q_INVOKABLE QVariantMap recoveredDraft() const { return recovered; }
  Q_INVOKABLE QString recoveryError() const { return blocked; }
  Q_INVOKABLE bool recoveryNeeded() const;
  Q_INVOKABLE QVariantMap read(QString name) const;
  Q_INVOKABLE QString write(QString name, QVariantMap data);
  Q_INVOKABLE QString preview(QVariantMap data, QVariantMap shell,
                              QVariantMap window);

  Q_INVOKABLE void workshop(QVariantMap args);
  Q_INVOKABLE void copyBrief(QString text);
  Q_INVOKABLE int artworkWidth(QString text) const;
  Q_INVOKABLE QString missingGlyphs(QString family, QString text) const;
signals:
  void workshopFinished(QVariantMap data);
  void workshopChanged();
  void desktopStatusChanged();
  void motionProfilesChanged();
  void geometryRead(QVariantMap values);
  void themeFinished(QString error, QString details);

private:
  struct Snapshot {
    bool exists = false;
    QByteArray bytes;
    bool operator==(const Snapshot &other) const {
      return exists == other.exists && bytes == other.bytes;
    }
  };
  struct PreviewFile { Snapshot original, written; };
  QString journal() const { return base + "/ricestudio/desktop-preview.json"; }
  QString reloadMarker() const { return base + "/ricestudio/reload-pending"; }
  void recoverDesktop();
  QVariantMap recovered;
  QString blocked;
  QMap<QString, PreviewFile> tracked;
  QMap<QString, Snapshot> reviewed;
  static bool inspect(const QString &path, Snapshot &result);
  QPointer<QProcess> workshopProcess;
  QFileSystemWatcher *watcher = nullptr;
  bool scanQueued = false;
  QVariantMap desktopStatus;
  QPointer<QProcess> themeProcess;
  void reloadHyprland();
  QVariantMap motionProfiles;
  void refreshMotion(unsigned revision);
  unsigned geometryRevision = 0;
  unsigned desktopRevision = 0;
  QString command;
  bool switching = false;
  QString current;
  QVariantMap themeInfo(QString slug, bool active) const;
  QString base;
  QString save(QString path, QByteArray content);
};
