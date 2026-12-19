#include <cstdlib>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJSValue>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlProperty>
#include <QFontInfo>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QScopeGuard>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "theme.h"
#include "translator.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class RiceStudioTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void profilesRoundtrip() {
        QTemporaryDir dir;
        Backend backend(dir.path());
        QVariantMap data{{"label","1"},{"active","Outline"}};
        QVERIFY(backend.write("live",data).isEmpty());
        QCOMPARE(backend.read("live"),data);
        QVERIFY(!backend.write("../unrelated",data).isEmpty());
        QDir(dir.path()).mkdir("omarchy");
        QVERIFY(write(dir.path()+"/omarchy/shell.toml","[bar]\ntext = \"#ffffff\"\n"));
        QVERIFY(!backend.preview(data,{{"bar.text","#888888"}},{}).isEmpty());
        QVERIFY(!backend.preview(data,{{"not.present",2}},{}).isEmpty());
        QVERIFY(write(dir.filePath("omarchy/shell.toml"),"[bar]\nsize-horizontal = 32\n"));
        QVERIFY(!backend.preview(data,{{"bar.size-horizontal",40}},{{"inner",4}}).isEmpty());
        QFile shell(dir.filePath("omarchy/shell.toml"));
        QVERIFY(shell.open(QIODevice::ReadOnly));
        QCOMPARE(shell.readAll(), QByteArray("[bar]\nsize-horizontal = 32\n"));
        QDir(dir.path()).mkdir("hypr");
        QVERIFY(backend.preview(data,{},{{"axis","Vertical"},{"travel",390},{"distance",35},{"enter",220},{"zoom",90}}).isEmpty());
        QFile f(dir.filePath("hypr/rice-studio.lua"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        QVERIFY(f.readAll().contains("slidefadevert 35%"));
        QVERIFY(backend.preview(data, {{"bar.position","right"},{"bar.size-vertical",38},
                                      {"bar.background-alpha",62},{"bar.scale-with-font",false}}, {}).isEmpty());
        const auto appearance = backend.currentBar();
        QCOMPARE(appearance.value("bar.position").toString(), QString("right"));
        QCOMPARE(appearance.value("bar.size-vertical").toInt(), 38);
        QCOMPARE(appearance.value("bar.background-alpha").toInt(), 62);
        QVERIFY(!appearance.value("bar.scale-with-font").toBool());
        QVERIFY(!backend.preview(data, {{"bar.position","diagonal"}}, {}).isEmpty());
        QCOMPARE(backend.currentBar().value("bar.position").toString(), QString("right"));

    }

    void interruptedPreview_data() {
        QTest::addColumn<int>("gap");
        for (int n : {7, 18, 12, 25})
            QTest::newRow(qPrintable(QString::number(n))) << n;
    }

    void interruptedPreview() {
        QFETCH(int, gap);
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        const auto path = dir.filePath("hypr/rice-studio.lua");
        const QByteArray original = "-- original 7\n";
        QVERIFY(write(path, original));
        {
            Backend writer(dir.path());
            QVERIFY(writer.write("saved", {{"outer", 7}}).isEmpty());
            for (int n : {18, 12})
                QVERIFY(writer.preview({{"outer", n}}, {}, {{"outer", n}}).isEmpty());
        }
        QFile lua(path);
        QVERIFY(lua.open(QIODevice::ReadOnly));
        auto bytes = lua.readAll();
        lua.close();
        QVERIFY(bytes.contains("gaps_out=12"));
        bytes.replace("gaps_out=12", "gaps_out=" + QByteArray::number(gap));
        QVERIFY(write(path, gap == 7 ? original : bytes));
        Backend restarted(dir.path());
        QCOMPARE(restarted.read("saved").value("outer").toInt(), 7);
        QCOMPARE(restarted.recoveredDraft().value("outer").toInt(), 12);
        QCOMPARE(restarted.previewConflicts().contains(path), gap == 25);
        QVERIFY(lua.open(QIODevice::ReadOnly));
        QCOMPARE(lua.readAll(), gap == 25 ? bytes : original);
        QCOMPARE(QFile::exists(dir.filePath("ricestudio/live.json")), gap == 25);
    }

    void processRestart() {
        if (qEnvironmentVariableIsSet("RICE_TEST_INTERRUPTION") &&
            QDir::homePath().startsWith(QDir::tempPath() + "/") &&
            qgetenv("PATH") == qgetenv("HOME")) {
            Backend writer;
            QVERIFY(writer.write("saved", {{"outer", 7}}).isEmpty());
            QVERIFY(writer.preview({{"outer", 12}}, {}, {{"outer", 12}}).isEmpty());
            QTRY_COMPARE(writer.property("desktopStatus").toMap().value("Hyprland").toString(),
                         "Written · reload failed");
            if (qgetenv("RICE_TEST_INTERRUPTION") == "apply") {
                QVERIFY(writer.write("saved", {{"outer", 12}}).isEmpty());
                writer.finishPreview();
            }
            std::_Exit(42);
        }
        for (const auto mode : {"preview", "apply"}) {
            QTemporaryDir home;
            QVERIFY(home.isValid());
            QVERIFY(QDir(home.path()).mkpath(".config/hypr"));
            const auto fake = home.filePath("hyprctl");
            QVERIFY(write(fake, "#!/bin/sh\nexit 1\n"));
            QVERIFY(QFile::setPermissions(fake, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
            QProcess child;
            auto env = QProcessEnvironment::systemEnvironment();
            env.insert("HOME", home.path());
            env.insert("PATH", home.path());
            env.insert("RICE_TEST_INTERRUPTION", mode);
            child.setProcessEnvironment(env);
            child.start(QCoreApplication::applicationFilePath(), {"processRestart"});
            QVERIFY(child.waitForFinished());
            QCOMPARE(child.exitCode(), 42);
            const auto oldHome = qgetenv("HOME"), oldPath = qgetenv("PATH");
            const auto reset = qScopeGuard([&] {
                qputenv("HOME", oldHome);
                qputenv("PATH", oldPath);
            });
            qputenv("HOME", home.path().toUtf8());
            qputenv("PATH", home.path().toUtf8());
            QVERIFY(write(fake, "#!/bin/sh\nexit 0\n"));
            Backend restarted;
            const bool committed = QByteArray(mode) == "apply";
            QCOMPARE(restarted.read("saved").value("outer").toInt(), committed ? 12 : 7);
            QCOMPARE(restarted.recoveredDraft().isEmpty(), committed);
            QCOMPARE(QFile::exists(home.filePath(".config/hypr/rice-studio.lua")), committed);
            if (committed)
                restarted.retryReload();
            QTRY_COMPARE(restarted.property("desktopStatus").toMap().value("Hyprland").toString(),
                         "Reload accepted");
            QVERIFY(!QFile::exists(home.filePath(".config/ricestudio/reload-pending")));
        }
    }

    void geometryOwnership() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        Backend backend(dir.path());
        const auto lua = [&] {
            QFile file(dir.filePath("hypr/rice-studio.lua"));
            return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray{};
        };
        QVariantMap values{{"inner", 5}, {"outer", 19}, {"border", 3}, {"corners", 10},
                           {"_ownedGeometry", QStringList{"corners"}}};
        QVERIFY(backend.preview(values, {}, values).isEmpty());
        QVERIFY(lua().contains("rounding=10"));
        QVERIFY(!lua().contains("general="));
        values["outer"] = 7;
        values["_ownedGeometry"] = QStringList{"corners", "outer"};
        QVERIFY(backend.preview(values, {}, values).isEmpty());
        QVERIFY(lua().contains("gaps_out=7"));
        QVERIFY(!lua().contains("border_size"));
        QVERIFY(!lua().contains("gaps_in"));
    }

    void inheritedGeometry() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto home = qgetenv("HOME"), path = qgetenv("PATH");
        const auto signature = qgetenv("HYPRLAND_INSTANCE_SIGNATURE");
        const auto reset = qScopeGuard([&] {
            qputenv("HOME", home);
            qputenv("PATH", path);
            if (signature.isNull())
                qunsetenv("HYPRLAND_INSTANCE_SIGNATURE");
            else
                qputenv("HYPRLAND_INSTANCE_SIGNATURE", signature);
        });
        const auto fake = dir.filePath("hyprctl");
        QVERIFY(write(fake, R"sh(#!/bin/sh
case "$3" in
 general:gaps_in) echo '{"css":"5 5 5 5"}' ;;
 general:gaps_out) echo '{"css":"19, 19, 19, 19"}' ;;
 general:border_size) echo '{"int":3}' ;;
 decoration:rounding_power) echo '{"float":3.5}' ;;
 decoration:rounding) echo '{"int":9}' ;;
esac
)sh"));
        QVERIFY(QFile::setPermissions(fake, QFile::ReadOwner | QFile::ExeOwner));
        qputenv("HOME", dir.path().toUtf8());
        qputenv("PATH", dir.path().toUtf8());
        qputenv("HYPRLAND_INSTANCE_SIGNATURE", "isolated");
        QVERIFY(QDir(dir.path()).mkpath(".config/hypr"));
        Backend backend;
        Theme theme(dir.filePath("current"));
        Translator translator(dir.filePath("language"));
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = engine.rootObjects().first();
        const auto value = [&](const char *key) {
            return window->property("cfg").value<QJSValue>().property(key).toInt();
        };
        QTRY_COMPARE(value("outer"), 19);
        QCOMPARE(window->property("cfg").value<QJSValue>().property("roundingPower").toNumber(), 3.5);
        QCOMPARE(value("inner"), 5);
        QCOMPARE(value("border"), 3);
        QCOMPARE(value("corners"), 9);
        QVERIFY(!window->property("dirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(window, "edit", Q_ARG(QVariant, QVariant(QVariantMap{{"corners", 10}}))));
        emit backend.geometryRead({{"inner", 6}, {"outer", 21}, {"border", 3}, {"corners", 9}});
        QCOMPARE(value("outer"), 21);
        QCOMPARE(value("corners"), 10);
        QVERIFY(QMetaObject::invokeMethod(window, "save", Q_ARG(QVariant, QVariant(false))));
        QCOMPARE(backend.geometryOwnership(), QStringList{"corners"});
        QTRY_VERIFY(!window->property("reloading").toBool());
        QTRY_COMPARE(value("outer"), 19);
        QCOMPARE(value("corners"), 10);
        QVERIFY(window->property("geometryStatus").toString().contains("corners"));
        QFile file(dir.filePath(".config/hypr/rice-studio.lua"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto lua = file.readAll();
        QVERIFY(lua.contains("rounding=10"));
        QVERIFY(!lua.contains("general="));
        file.close();
        window->setProperty("page", 2);
        QVariant flush;
        QVERIFY(QMetaObject::invokeMethod(window, "styleValues", Q_RETURN_ARG(QVariant, flush),
                                          Q_ARG(QVariant, QVariant(1))));
        QVERIFY(QMetaObject::invokeMethod(window, "edit", Q_ARG(QVariant, flush)));
        QCOMPARE(value("border"), 3);
        QCOMPARE(value("outer"), 0);
        QVERIFY(QMetaObject::invokeMethod(window, "edit", Q_ARG(QVariant, QVariant(QVariantMap{{"outer", 7}}))));
        QVERIFY(QMetaObject::invokeMethod(window, "save", Q_ARG(QVariant, QVariant(false))));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto updated = file.readAll();
        QVERIFY(updated.contains("gaps_out=7"));
        QVERIFY(!updated.contains("border_size"));
        QTRY_VERIFY(!window->property("reloading").toBool());
        QTRY_VERIFY(window->property("geometryStatus").toString().contains("outer"));
        QCOMPARE(value("outer"), 7);
        Backend reopened;
        QVERIFY(reopened.geometryOwnership().contains("outer"));
        QVERIFY(!reopened.geometryOwnership().contains("border"));
        auto *view = qobject_cast<QQuickWindow *>(window);
        QVERIFY(view);
        QTRY_VERIFY(item(view->contentItem(), "ownership-outer"));
        auto *mode = item(view->contentItem(), "ownership-outer");
        const auto click = [view](QQuickItem *button) {
            QTest::mouseClick(view, Qt::LeftButton, Qt::NoModifier,
                              button->mapToScene(button->boundingRect().center()).toPoint());
        };
        QCOMPARE(mode->property("text").toString(), "Custom");
        auto *pin = item(view->contentItem(), "pin-outer");
        QVERIFY(pin);
        pin->forceActiveFocus(Qt::TabFocusReason);
        const auto border = [mode] {
            return QQmlProperty::read(mode, "background.border.width").toInt();
        };
        const int selectedWidth = border();
        QTest::keyClick(view, Qt::Key_Tab);
        QTRY_VERIFY(mode->property("visualFocus").toBool());
        QVERIFY(border() > selectedWidth);
        QTest::keyClick(view, Qt::Key_Space);
        QTRY_VERIFY(!mode->isEnabled());
        QTest::keyClick(view, Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(mode->isEnabled());
        QCOMPARE(mode->property("text").toString(), "Custom");
        click(mode);
        QCOMPARE(mode->property("text").toString(), "System");
        QVERIFY(window->property("dirty").toBool());
        QVERIFY(backend.geometryOwnership().contains("outer"));
        auto *tabReset = item(view->contentItem(), "reset-tab");
        QVERIFY(tabReset);
        click(tabReset);
        QCOMPARE(value("outer"), 7);
        QCOMPARE(mode->property("text").toString(), "Custom");
        QVERIFY(!window->property("dirty").toBool());
        auto *toggle = item(view->contentItem(), "live-desktop");
        auto *discard = item(view->contentItem(), "discard-all");
        QVERIFY(toggle && discard);
        click(toggle);
        QSignalSpy observed(&backend, &Backend::geometryRead);
        click(mode);
        QTRY_VERIFY(!observed.isEmpty());
        QTRY_COMPARE(value("outer"), 19);
        QVERIFY(window->property("dirty").toBool());
        observed.clear();
        click(discard);
        QTRY_VERIFY(!observed.isEmpty());
        QCOMPARE(value("outer"), 7);
        QCOMPARE(mode->property("text").toString(), "Custom");
        QVERIFY(!window->property("dirty").toBool());
        observed.clear();
        click(mode);
        QVERIFY(QMetaObject::invokeMethod(window, "save", Q_ARG(QVariant, QVariant(false))));
        QTRY_VERIFY(!observed.isEmpty());
        QTRY_COMPARE(value("outer"), 19);
        QVERIFY(!window->property("dirty").toBool());
        QVERIFY(!backend.geometryOwnership().contains("outer"));
        file.close();
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto released = file.readAll();
        QVERIFY(!released.contains("gaps_out"));
        QVERIFY(released.contains("rounding=0"));
        QVERIFY(released.contains("gaps_in=0"));
        file.close();
        QVERIFY(QFile::setPermissions(fake, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        QVERIFY(write(fake, R"sh(#!/bin/sh
case "$3" in
 general:gaps_in) echo '{"css":"2 4"}' ;;
 general:gaps_out) echo '{"css":"10, 5, 15, 8"}' ;;
 decoration:rounding_power) echo '{"float":3.5}' ;;
esac
)sh"));
        observed.clear();
        backend.refreshGeometry();
        QTRY_VERIFY(!observed.isEmpty());
        const auto batch = observed.last().first().toMap();
        QCOMPARE(batch.value("outer").toString(), "10 5 15 8");
        QCOMPARE(batch.value("inner").toString(), "2 4 2 4");
        QVERIFY(!batch.contains("corners"));
        QVERIFY(!window->property("dirty").toBool());
        auto *expand = item(view->contentItem(), "sides-outer");
        QVERIFY(expand);
        click(expand);
        QTRY_VERIFY(item(view->contentItem(), "outer-1")->isVisible());
        auto *right = item(view->contentItem(), "outer-1");
        right->forceActiveFocus();
        QTest::keyClick(view, Qt::Key_Right);
        const auto outer = [&] { return window->property("cfg").value<QJSValue>().property("outer").toString(); };
        QTRY_COMPARE(outer(), "10 6 15 8");
        QTest::keyClick(view, Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(outer(), "10 5 15 8");
        QVERIFY(!window->property("dirty").toBool());
        QVERIFY(QMetaObject::invokeMethod(window, "edit", Q_ARG(QVariant,
            QVariant(QVariantMap{{"outer","10 6 15 8"},{"roundingPower",4.5}}))));
        QVERIFY(QMetaObject::invokeMethod(window, "save", Q_ARG(QVariant, QVariant(false))));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto asymmetric = file.readAll();
        QVERIFY(asymmetric.contains("gaps_out={top=10,right=6,bottom=15,left=8}"));
        QVERIFY(asymmetric.contains("rounding_power=4.5"));
        QCOMPARE(backend.read("saved").value("outer").toString(), "10 6 15 8");
        QVERIFY(backend.geometryOwnership().contains("roundingPower"));
        QTRY_VERIFY(!window->property("reloading").toBool());
        QTRY_VERIFY(window->property("geometryStatus").toString().contains("roundingPower"));
    }

    void reopenAllDrafts() {
        QTemporaryDir dir;
        for (auto sub : {"hypr", "current/theme", "omarchy/themes/demo"})
            QVERIFY(QDir(dir.path()).mkpath(sub));
        const auto command = dir.filePath("refresh");
        QVERIFY(write(command, "#!/bin/sh\ncd \"$(dirname \"$0\")\"\ncp omarchy/themes/demo/colors.toml current/theme/colors.toml\n"));
        QVERIFY(QFile::setPermissions(command, QFile::ReadOwner | QFile::ExeOwner));
        QVERIFY(write(dir.filePath("current/theme.name"), "demo\n"));
        QVERIFY(write(dir.filePath("omarchy/themes/demo/colors.toml"), "accent = \"#112233\"\n"));
        QVERIFY(QFile::copy(dir.filePath("omarchy/themes/demo/colors.toml"), dir.filePath("current/theme/colors.toml")));
        QVERIFY(write(dir.filePath("omarchy/shell.json"), R"({"bar":{"position":"top"}})"));
        {
            Backend writer(dir.path(), command);
            QVERIFY(writer.preview({{"outer",12},{"bar.position","right"}},
                                   {{"bar.position","right"}}, {{"outer",12}}).isEmpty());
            QSignalSpy finished(&writer, &Backend::themeFinished);
            QVERIFY(writer.changeTheme("preview", "demo", {{"accent","#abcdef"},{"mode","dark"},{"muted","#667788"}},
                                       {{"baseAccent","#abcdef"}}).isEmpty());
            QVERIFY(finished.wait());
            QVERIFY(finished.first().first().toString().isEmpty());
        }
        Backend backend(dir.path(), command);
        Theme theme(dir.filePath("current"));
        Translator translator(dir.filePath("language"));
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = engine.rootObjects().first();
        QTRY_VERIFY(!backend.recoveryNeeded() && window->property("action").toString().isEmpty());
        const auto cfg = window->property("cfg").value<QJSValue>();
        QCOMPARE(cfg.property("outer").toInt(), 12);
        QCOMPARE(cfg.property("bar.position").toString(), "right");
        QCOMPARE(cfg.property("baseAccent").toString(), "#abcdef");
        QCOMPARE(backend.currentTheme()["colors"].toMap()["accent"].toString(), "#112233");
        QCOMPARE(backend.currentBar()["bar.position"].toString(), "top");
        QVERIFY(!QFile::exists(dir.filePath("hypr/rice-studio.lua")));
        QVERIFY(!window->property("live").toBool());
    }

    void combinedRecovery() {
        for (const bool conflict : {false, true}) {
            QTemporaryDir dir;
            QVERIFY(dir.isValid());
            for (auto sub : {"hypr", "current/theme", "omarchy/themes/demo"})
                QVERIFY(QDir(dir.path()).mkpath(sub));
            const auto palette = dir.filePath("omarchy/themes/demo/colors.toml");
            const auto shell = dir.filePath("omarchy/shell.json");
            const auto lua = dir.filePath("hypr/rice-studio.lua");
            const auto command = dir.filePath("refresh");
            QVERIFY(write(command, "#!/bin/sh\ncd \"$(dirname \"$0\")\"\ncp omarchy/themes/demo/colors.toml current/theme/colors.toml\n"));
            QVERIFY(QFile::setPermissions(command, QFile::ReadOwner | QFile::ExeOwner));
            QVERIFY(write(dir.filePath("current/theme.name"), "demo\n"));
            QVERIFY(write(dir.filePath("current/theme/colors.toml"), "accent = \"#abcdef\"\n"));
            QVERIFY(write(shell, R"({"bar":{"position":"top"}})"));
            {
                Backend writer(dir.path(), command);
                QVERIFY(writer.write("saved", {{"outer",7}}).isEmpty());
                QVERIFY(writer.preview({{"outer",12},{"bar.position","right"}},
                                       {{"bar.position","right"}}, {{"outer",12}}).isEmpty());
            }
            const auto journal = dir.filePath("ricestudio/preview.json");
            QVERIFY(write(journal, R"({"slug":"demo","pending":true,"before":{"colors.toml":"b2xkCg=="},"intended":{"colors.toml":"bmV3Cg=="}})"));
            QVERIFY(write(palette, conflict ? "new\n" : "external\n"));
            if (conflict)
                QVERIFY(write(lua, "external\n"));
            Backend restarted(dir.path(), command);
            QCOMPARE(restarted.recoveredDraft().value("outer").toInt(), 12);
            QCOMPARE(restarted.recoveredDraft().value("bar.position").toString(), "right");
            QCOMPARE(restarted.previewConflicts().isEmpty(), !conflict);
            QCOMPARE(restarted.currentBar().value("bar.position").toString(), conflict ? "right" : "top");
            QSignalSpy finished(&restarted, &Backend::themeFinished);
            auto recover = [&] {
                QVERIFY(restarted.changeTheme("recover", "demo", {}, {}).isEmpty());
                QVERIFY(finished.wait());
            };
            recover();
            if (!conflict) {
                QVERIFY(!finished.takeFirst().first().toString().isEmpty());
                QVERIFY(restarted.recoveryNeeded());
                QFile external(palette);
                QVERIFY(external.open(QIODevice::ReadOnly));
                QCOMPARE(external.readAll(), "external\n");
                QVERIFY(!QFile::exists(lua));
                QVERIFY(write(palette, "new\n"));
                recover();
            } else {
                QCOMPARE(restarted.previewConflicts().size(), 1);
                QVERIFY(restarted.restorePreview().isEmpty());
            }
            QVERIFY(finished.takeFirst().first().toString().isEmpty());
            QVERIFY(!restarted.recoveryNeeded());
            QVERIFY(!QFile::exists(lua));
            QCOMPARE(restarted.currentBar().value("bar.position").toString(), "top");
            Backend again(dir.path(), command);
            QVERIFY(again.recoveredDraft().isEmpty());
            QVERIFY(!again.recoveryNeeded());
        }
    }

    void recoveredEditor() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        {
            Backend writer(dir.path());
            QVERIFY(writer.write("saved", {{"outer", 7}}).isEmpty());
            QVERIFY(writer.preview({{"outer", 12}}, {}, {{"outer", 12}}).isEmpty());
        }
        Backend backend(dir.path());
        Theme theme(dir.filePath("current"));
        Translator translator(dir.filePath("language"));
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = engine.rootObjects().first();
        for (auto name : {"cfg", "applied", "saved"})
            QCOMPARE(window->property(name).value<QJSValue>().property("outer").toInt(),
                     QByteArray(name) == "cfg" ? 12 : 7);
        QVERIFY(!window->property("live").toBool());
        QVERIFY(window->property("dirty").toBool());
        QVERIFY(!window->property("notice").toString().isEmpty());
    }

    void committedRestart() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        {
            Backend writer(dir.path());
            QVERIFY(writer.preview({{"outer", 12}}, {}, {{"outer", 12}}).isEmpty());
            QVERIFY(writer.write("saved", {{"outer", 12}}).isEmpty());
            QVERIFY(write(dir.filePath("ricestudio/reload-pending"), "pending"));
        }
        Backend restarted(dir.path());
        QVERIFY(restarted.recoveredDraft().isEmpty());
        QCOMPARE(restarted.read("saved").value("outer").toInt(), 12);
        QVERIFY(QFile::exists(dir.filePath("hypr/rice-studio.lua")));
        QCOMPARE(restarted.property("desktopStatus").toMap().value("Hyprland").toString(),
                 "Written · reload failed");
        QVERIFY(write(dir.filePath("ricestudio/desktop-preview.json"), "{broken"));
        Backend damaged(dir.path());
        QVERIFY(!damaged.recoveryError().isEmpty());
        QVERIFY(!damaged.preview({}, {}, {{"outer", 7}}).isEmpty());
        QCOMPARE(damaged.read("live").value("outer").toInt(), 12);
    }

    void conflictBlocksEntirePreview() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(QDir(dir.path()).mkpath("hypr"));
        const auto lua = dir.filePath("hypr/rice-studio.lua");
        const auto shell = dir.filePath("omarchy/shell.json");
        const auto original = QByteArray("-- original Lua with comments\n");
        QVERIFY(write(lua, original));
        Backend backend(dir.path());
        QVERIFY(backend.preview({{"outer", 0}}, {{"bar.position", "right"}}, {{"outer", 0}}).isEmpty());
        QVERIFY(write(lua, "-- edited"));
        QVERIFY(!backend.preview({{"outer", 7}}, {{"bar.position", "left"}}, {{"outer", 7}}).isEmpty());
        QCOMPARE(backend.currentBar().value("bar.position").toString(), "right");
        QCOMPARE(backend.read("live").value("outer").toInt(), 0);
        QCOMPARE(backend.previewConflicts(), QStringList{lua});
        QVERIFY(write(lua, "-- edited again"));
        QVERIFY(!backend.restorePreview().isEmpty());
        QVERIFY(QFile::exists(shell));
        QCOMPARE(backend.previewConflicts(), QStringList{lua});
        QVERIFY(backend.restorePreview().isEmpty());
        QVERIFY(!QFile::exists(shell));
        QFile restored(lua);
        QVERIFY(restored.open(QIODevice::ReadOnly));
        QCOMPARE(restored.readAll(), original);
        QFile copy(backend.property("desktopStatus").toMap().value("Backup").toString() + "/rice-studio.lua");
        QVERIFY(copy.open(QIODevice::ReadOnly));
        QCOMPARE(copy.readAll(), "-- edited again");
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void flushStaysInEditorUntilSave_data() {
        QTest::addColumn<bool>("existing");
        QTest::addColumn<bool>("explicitOff");
        QTest::addColumn<bool>("externalEdit");
        QTest::newRow("fresh") << false << false << false;
        QTest::newRow("external-edit") << false << false << true;
        QTest::newRow("existing") << true << false << false;
        QTest::newRow("save-with-live-off") << false << true << false;
    }

    void flushStaysInEditorUntilSave() {
        QFETCH(bool, existing);
        QFETCH(bool, explicitOff);
        QFETCH(bool, externalEdit);
        QTemporaryDir home;
        QVERIFY(home.isValid());
        const auto oldHome = qgetenv("HOME");
        const auto oldPath = qgetenv("PATH");
        const auto restoreEnvironment = qScopeGuard([&] {
            qputenv("HOME", oldHome);
            qputenv("PATH", oldPath);
        });
        const auto command = home.filePath("hyprctl");
        QVERIFY(write(command, R"sh(#!/bin/sh
if [ "$*" = "reload config-only" ]; then
    echo reload >> "$HOME/calls"
    if [ -f "$HOME/fail-reload" ]; then exit 1; fi
fi
)sh"));
        QVERIFY(QFile::setPermissions(command, QFile::ReadOwner | QFile::ExeOwner));
        QVERIFY(QFileInfo(command).isExecutable());

        qputenv("HOME", home.path().toUtf8());
        qputenv("PATH", home.path().toUtf8() + ":" + oldPath);
        QCOMPARE(QDir::homePath(), home.path());
        const QDir config(home.filePath(".config"));
        QVERIFY(config.mkpath("hypr"));
        QVERIFY(config.mkpath("omarchy"));
        QVERIFY(config.mkpath("ricestudio"));
        const auto lua = config.filePath("hypr/rice-studio.lua");
        const auto live = config.filePath("ricestudio/live.json");
        const auto saved = config.filePath("ricestudio/saved.json");
        const QByteArray originalLua = "-- Managed by Rice Studio\nhl.config({general={gaps_out=12}})\n";
        const QByteArray originalJson = "{ \"outer\": 12 }\n";
        if (existing) {
            QVERIFY(write(lua, originalLua));
            QVERIFY(write(live, originalJson));
            QVERIFY(write(saved, originalJson));
        }

        Backend backend(config.path());
        Theme theme(config.filePath("current"));
        Translator translator(home.filePath("language"));
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        if (explicitOff)
            window->setProperty("live", false);
        window->setProperty("page", 2);
        QTRY_VERIFY(item(window->contentItem(), "preset-Flush"));
        auto *flush = item(window->contentItem(), "preset-Flush");
        auto *specimen = item(window->contentItem(), "window-specimen");
        QVERIFY(specimen);
        if (!existing && !explicitOff) {
            auto *review = item(window->contentItem(), "review-preview");
            auto *reset = item(window->contentItem(), "reset-tab");
            QVERIFY(review && reset);
            window->setProperty("notice", "");
            QTest::qWait(60);
            const auto previewPosition = specimen->mapToScene({});
            const auto presetPosition = flush->mapToScene({});
            const auto resetPosition = reset->mapToScene({});
            window->setProperty("notice", QString(400, 'A'));
            QTRY_VERIFY(review->isVisible());
            QTest::qWait(60);
            QCOMPARE(specimen->mapToScene({}), previewPosition);
            QCOMPARE(flush->mapToScene({}), presetPosition);
            QCOMPARE(reset->mapToScene({}), resetPosition);
            QVERIFY(review->mapToScene({}).y() > presetPosition.y());
            window->setProperty("notice", "");
            QTest::qWait(60);
            QCOMPARE(flush->mapToScene({}), presetPosition);

            const auto hover = [window](QQuickItem *tile) {
                QTest::mouseMove(window, tile->mapToScene(tile->boundingRect().center()).toPoint());
            };
            const auto preview = [window] { return window->property("previewTile").value<QQuickItem *>(); };
            auto *soft = item(window->contentItem(), "preset-Soft");
            QVERIFY(soft);
            // The previous window may have closed with the cursor already over Flush.
            QTest::mouseMove(window, QPoint(12, 12));
            hover(flush);
            QTRY_COMPARE(preview(), flush);
            QTest::mouseMove(window, QPoint(12, 12));
            QTest::qWait(40);
            QCOMPARE(preview(), flush);
            hover(soft);
            QTRY_COMPARE(preview(), soft);
            QTest::qWait(200);
            QCOMPARE(preview(), soft);
            QTest::mouseMove(window, QPoint(12, 12));
            QTRY_VERIFY(!preview());
            QVERIFY(!window->property("dirty").toBool());
        }
        const auto outer = [](QObject *object, const char *name) {
            return object->property(name).value<QJSValue>().toVariant().toMap().value("outer", -1).toInt();
        };
        const auto headerBounds = [window] {
            QList<QRectF> bounds;
            for (auto key : {"change-summary", "discard-all", "apply-all"}) {
                auto *button = item(window->contentItem(), key);
                if (button)
                    bounds << button->mapRectToScene(button->boundingRect());
            }
            return bounds;
        };
        QTest::qWait(60);
        const auto savedHeader = headerBounds();
        QCOMPARE(savedHeader.size(), 3);
        const int baseline = existing ? 12 : 7;
        QCOMPARE(outer(specimen, "values"), baseline);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          flush->mapToScene(flush->boundingRect().center()).toPoint());
        QTRY_COMPARE(outer(window, "cfg"), 0);
        QTest::qWait(250); // Allow the 105 ms geometry debounce to fire.
        QCOMPARE(outer(specimen, "values"), 0);
        QVERIFY(window->property("dirty").toBool());
        QCOMPARE(headerBounds(), savedHeader);
        const auto checkFile = [&](const QString &path, const QByteArray &original) {
            QFile file(path);
            if (existing) {
                QVERIFY(file.open(QIODevice::ReadOnly));
                QCOMPARE(file.readAll(), original);
            } else {
                QVERIFY(!file.exists());
            }
        };
        checkFile(lua, originalLua);
        checkFile(live, originalJson);
        checkFile(saved, originalJson);
        QCOMPARE(lines(home.filePath("calls")), 0);
        QVERIFY(!window->property("live").toBool());
        QCOMPARE(outer(window, "applied"), baseline);
        QCOMPARE(outer(window, "saved"), baseline);

        const auto click = [&](QQuickItem *control) {
            QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                              control->mapToScene(control->boundingRect().center()).toPoint());
        };
        const auto calls = home.filePath("calls");
        int reloads = 0;
        if (externalEdit) {
            auto *toggle = item(window->contentItem(), "live-desktop");
            auto *discard = item(window->contentItem(), "discard-all");
            QVERIFY(toggle && discard && discard->isEnabled());
            click(toggle);
            QTRY_COMPARE(lines(calls), 1);
            QFile file(lua);
            QVERIFY(file.open(QIODevice::ReadWrite));
            const auto timestamp = file.fileTime(QFileDevice::FileModificationTime);
            auto external = file.readAll();
            QVERIFY(external.contains("gaps_out=0"));
            external.replace("gaps_out=0", "gaps_out=19");
            QVERIFY(file.seek(0));
            QCOMPARE(file.write(external), external.size());
            QVERIFY(file.flush());
            QVERIFY(file.setFileTime(timestamp, QFileDevice::FileModificationTime));
            file.close();
            QCOMPARE(QFileInfo(lua).lastModified(), timestamp);
            QFile snapshot(live);
            QVERIFY(snapshot.open(QIODevice::ReadOnly));
            const auto before = snapshot.readAll();
            QCOMPARE(backend.read("live").value("outer", -1).toInt(), 0);
            click(discard);
            QTest::qWait(250); // Include the deferred geometry write.
            QCOMPARE(outer(window, "cfg"), 0);
            QCOMPARE(outer(window, "applied"), 0);
            QCOMPARE(outer(window, "saved"), baseline);
            QVERIFY(window->property("live").toBool());
            QVERIFY(file.open(QIODevice::ReadOnly));
            QCOMPARE(file.readAll(), external);
            QFile after(live);
            QVERIFY(after.open(QIODevice::ReadOnly));
            QCOMPARE(after.readAll(), before);
            QVERIFY(!QFile::exists(saved));
            QCOMPARE(lines(calls), 1);
            auto *dialog = window->findChild<QObject *>("preview-conflict");
            QVERIFY(dialog);
            QTRY_VERIFY(dialog->property("visible").toBool());
            QVERIFY(QMetaObject::invokeMethod(dialog, "reject"));
            QTRY_VERIFY(!dialog->property("visible").toBool());
            QVERIFY(window->property("live").toBool());
            QCOMPARE(outer(window, "cfg"), 0);
            const auto cancelConflict = [&] {
                QTRY_VERIFY(dialog->property("visible").toBool());
                QVERIFY(QMetaObject::invokeMethod(dialog, "reject"));
                QTRY_VERIFY(!dialog->property("visible").toBool());
                QCOMPARE(outer(window, "cfg"), 0);
                QVERIFY(window->property("live").toBool());
            };
            auto *reset = item(window->contentItem(), "reset-tab");
            QVERIFY(reset);
            click(reset);
            cancelConflict();
            click(toggle);
            cancelConflict();
            QVERIFY(toggle->property("checked").toBool());
            QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
            cancelConflict();
            QVERIFY(!QFile::exists(saved));
            QVERIFY(!window->close());
            auto *ask = window->findChild<QObject *>("close-all-dialog");
            QVERIFY(ask);
            QTRY_VERIFY(ask->property("visible").toBool());
            QVERIFY(QMetaObject::invokeMethod(ask, "discarded"));
            QVERIFY(QMetaObject::invokeMethod(ask, "close"));
            cancelConflict();
            auto *soft = item(window->contentItem(), "preset-Soft");
            QVERIFY(soft);
            click(soft);
            QTest::qWait(250);
            QCOMPARE(outer(window, "cfg"), 18);
            QCOMPARE(outer(window, "applied"), 0);
            QCOMPARE(lines(calls), 1);
            QFile preserved(lua);
            QVERIFY(preserved.open(QIODevice::ReadOnly));
            QCOMPARE(preserved.readAll(), external);
            auto *review = item(window->contentItem(), "review-preview");
            QVERIFY(review && review->isVisible());
            click(review);
            QTRY_VERIFY(dialog->property("visible").toBool());
            QVERIFY(QMetaObject::invokeMethod(dialog, "reset"));
            QTRY_COMPARE(lines(calls), 2);
            QTRY_VERIFY(!window->property("reloading").toBool());
            QCOMPARE(outer(window, "cfg"), baseline);
            QCOMPARE(outer(window, "applied"), baseline);
            QVERIFY(!QFile::exists(lua));
            QVERIFY(!QFile::exists(live));
            QVERIFY(window->property("conflictPaths").toString().isEmpty());
            return;
        }
        if (existing) {
            auto *liveSwitch = item(window->contentItem(), "live-desktop");
            QVERIFY(liveSwitch);
            click(liveSwitch);
            QTRY_COMPARE(lines(calls), 1);
            QCOMPARE(outer(window, "applied"), 0);
            QCOMPARE(outer(window, "saved"), baseline);
            QCOMPARE(backend.read("live").value("outer", -1).toInt(), 0);
            click(liveSwitch);
            QTRY_COMPARE(lines(calls), 2);
            QCOMPARE(outer(window, "cfg"), 0);
            QCOMPARE(outer(window, "applied"), baseline);
            QCOMPARE(outer(window, "saved"), baseline);
            QCOMPARE(backend.read("live").value("outer", -1).toInt(), baseline);
            checkFile(saved, originalJson);
            QFile restored(lua);
            QVERIFY(restored.open(QIODevice::ReadOnly));
            QVERIFY(restored.readAll().contains("gaps_out=12"));
            reloads = 2;
        }

        if (explicitOff) {
            window->setProperty("page", 1);
            QTRY_VERIFY(item(window->contentItem(), "preset-Slim"));
            click(item(window->contentItem(), "preset-Slim"));
            window->setProperty("page", 2);
            auto *reset = item(window->contentItem(), "reset-tab");
            auto *discard = item(window->contentItem(), "discard-all");
            auto *apply = item(window->contentItem(), "apply-all");
            QVERIFY(reset && discard && apply);
            QVERIFY(reset->isVisible() && reset->isEnabled());
            const auto position = [](QQuickItem *button) {
                return button->mapToScene(button->boundingRect().center());
            };
            QVERIFY(position(reset).y() > window->height() * 0.8);
            QVERIFY(position(reset).x() < window->width() / 2);
            QCOMPARE(position(discard).y(), position(apply).y());
            QVERIFY(position(discard).x() < position(apply).x());
            const auto barHeight = [&] {
                return window->property("cfg").value<QJSValue>().property("bar.size-horizontal").toInt();
            };
            QCOMPARE(barHeight(), 26);
            click(reset);
            QCOMPARE(outer(window, "cfg"), baseline);
            QCOMPARE(barHeight(), 26);
            QVERIFY(!reset->isEnabled());
            QVERIFY(discard->isEnabled() && apply->isEnabled());
            QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
            QCOMPARE(outer(window, "cfg"), 0);
            click(discard);
            QCOMPARE(outer(window, "cfg"), baseline);
            QCOMPARE(barHeight(), 32);
            QVERIFY(!window->property("dirty").toBool());
            QVERIFY(!discard->isEnabled() && !apply->isEnabled());
            QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
            QCOMPARE(outer(window, "cfg"), 0);
            QCOMPARE(barHeight(), 26);
            QCOMPARE(lines(calls), 0);
            QVERIFY(write(home.filePath("fail-reload"), "fail"));
        }
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QVERIFY2(window->property("error").toString().isEmpty(), qPrintable(window->property("error").toString()));
        QTRY_COMPARE(lines(calls), reloads + 1);
        QFile generated(lua);
        QVERIFY(generated.open(QIODevice::ReadOnly));
        QVERIFY(generated.readAll().contains("gaps_out=0"));
        QCOMPARE(backend.read("saved").value("outer", -1).toInt(), 0);
        QCOMPARE(backend.read("live").value("outer", -1).toInt(), 0);
        QVERIFY(!window->property("dirty").toBool());

        if (explicitOff) {
            QCOMPARE(backend.read("saved").value("bar.size-horizontal").toInt(), 26);
            QTRY_VERIFY(window->property("reloadFailed").toBool());
            QVERIFY(QFile::remove(home.filePath("fail-reload")));
            const QByteArray external = "-- external edit\n";
            QVERIFY(write(lua, external));
            auto *retry = item(window->contentItem(), "apply-all");
            QVERIFY(retry && retry->isEnabled());
            QTest::qWait(60);
            QCOMPARE(headerBounds(), savedHeader);
            click(retry);
            QTRY_COMPARE(lines(calls), 2);
            QTRY_COMPARE(backend.property("desktopStatus").toMap().value("Hyprland").toString(),
                         QString("Reload accepted"));
            QFile untouched(lua);
            QVERIFY(untouched.open(QIODevice::ReadOnly));
            QCOMPARE(untouched.readAll(), external);
        }
        if (!existing)
            return;

        // Recreate the editor from the files written by Save.
        window->close();
        QQmlApplicationEngine reopened;
        reopened.rootContext()->setContextProperty("translator", &translator);
        reopened.rootContext()->setContextProperty("theme", &theme);
        reopened.rootContext()->setContextProperty("backend", &backend);
        reopened.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!reopened.rootObjects().isEmpty());
        window = qobject_cast<QQuickWindow *>(reopened.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->setProperty("page", 2);
        QTRY_VERIFY(item(window->contentItem(), "preset-Soft"));
        QVERIFY(!window->property("live").toBool());
        for (auto name : {"cfg", "applied", "saved"})
            QCOMPARE(outer(window, name), 0);

        auto *liveSwitch = item(window->contentItem(), "live-desktop");
        auto *soft = item(window->contentItem(), "preset-Soft");
        QVERIFY(liveSwitch);
        click(liveSwitch);
        click(soft);
        QCOMPARE(outer(window, "cfg"), 18);
        QCOMPARE(outer(window, "applied"), 0);
        click(liveSwitch);
        QTest::qWait(250);
        QCOMPARE(outer(window, "cfg"), 18);
        QCOMPARE(outer(window, "applied"), 0);
        QCOMPARE(backend.read("live").value("outer", -1).toInt(), 0);
        QCOMPARE(lines(calls), 3);

        click(liveSwitch);
        QTRY_COMPARE(lines(calls), 4);
        QCOMPARE(outer(window, "applied"), 18);
        QVERIFY(!window->close());
        auto *dialog = window->findChild<QObject *>("close-all-dialog");
        QVERIFY(dialog);
        QTRY_VERIFY(dialog->property("visible").toBool());
        QVERIFY(QMetaObject::invokeMethod(dialog, "discarded"));
        QTRY_COMPARE(lines(calls), 5);
        QTest::qWait(250);
        QCOMPARE(lines(calls), 5);
        for (auto name : {"cfg", "applied", "saved"})
            QCOMPARE(outer(window, name), 0);
        QCOMPARE(backend.read("live").value("outer", -1).toInt(), 0);
        QCOMPARE(backend.read("saved").value("outer", -1).toInt(), 0);
        QFile discarded(lua);
        QVERIFY(discarded.open(QIODevice::ReadOnly));
        QVERIFY(discarded.readAll().contains("gaps_out=0"));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp language and theme, so the test never depends on the desktop's.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        QVERIFY(QDir().mkpath(dir.filePath("current/theme")));
        QVERIFY(QDir().mkpath(dir.filePath("omarchy/themes/test-active")));
        QVERIFY(write(dir.filePath("current/theme.name"),"test-active\n"));
        QVERIFY(write(dir.filePath("omarchy/shell.json"),
                      R"({"bar":{"position":"top","layout":{"left":[{"id":"omarchy.menu","testOption":true},{"id":"adil.ricestudio"},{"id":"omarchy.audio"}],"center":[{"id":"omarchy.clock","format":"HH:mm","formatAlt":"dddd"}],"tray":[{"id":"status.network","persistent":true}]}},"external":{"key":42}})"));
        const auto original = dir.filePath("omarchy/themes/test-active/colors.toml");
        QVERIFY(write(original, R"(mode = "dark"
background = "#060b13"
foreground = "#c8d9e8"
accent = "#96d9de"
red = "#f6ae98"
muted = "#56667e"
dark_foreground = "#8b9bb2"
)"));
        QVERIFY(QFile::copy(original,dir.filePath("current/theme/colors.toml")));
        Theme theme(dir.filePath("current"));
        const auto command = dir.filePath("omarchy-test");
        QVERIFY(write(command, R"sh(#!/bin/sh
cd "$(dirname "$0")"
[ "$*" = 'theme set test-active' ] && [ "$OMARCHY_THEME_SKIP_BACKGROUND" = 1 ] || exit 1
cp omarchy/themes/test-active/colors.toml current/theme/colors.toml
echo $$ >current/theme.generation
)sh"));
        QVERIFY(QFile::setPermissions(command, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner));
        Backend backend(dir.path(), command);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        // Check the actual first frame. A button can have the correct state
        // while its indicator stays blank until the first toggle.
        QTRY_VERIFY(item(window->contentItem(), "pin-label"));
        const auto *initialPin = item(window->contentItem(), "pin-label");
        const auto initialFrame = window->grabWindow();
        QVERIFY(!initialFrame.isNull());
        const auto centerOfPin = initialPin->mapToScene(initialPin->boundingRect().center());
        const auto pinPixels = initialFrame.copy(QRectF(
            (centerOfPin - QPointF(8, 8)) * initialFrame.devicePixelRatio(),
            QSizeF(16, 16) * initialFrame.devicePixelRatio()).toAlignedRect());
        int lightest = 0, darkest = 255;
        for (int y = 0; y < pinPixels.height(); ++y) {
            for (int x = 0; x < pinPixels.width(); ++x) {
                const int lightness = pinPixels.pixelColor(x, y).lightness();
                lightest = qMax(lightest, lightness);
                darkest = qMin(darkest, lightness);
            }
        }
        QVERIFY(lightest - darkest > 60);

        QDir(dir.path()).mkdir("hypr");
        // This interaction exercises desktop writes with Live explicitly enabled.
        if (!window->property("live").toBool()) {
            auto *liveSwitch = item(window->contentItem(), "live-desktop");
            QVERIFY(liveSwitch);
            QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                              liveSwitch->mapToScene(liveSwitch->boundingRect().center()).toPoint());
        }
        QVERIFY(window->property("live").toBool());
        window->setProperty("page",2);
        QTest::qWait(50);
        auto *flush=item(window->contentItem(),"preset-Flush");
        QVERIFY(flush);
        QTest::mouseClick(window,Qt::LeftButton,Qt::NoModifier,flush->mapToScene(flush->boundingRect().center()).toPoint());
        QTRY_VERIFY(QFile::exists(dir.filePath("hypr/rice-studio.lua")));
        QFile generated(dir.filePath("hypr/rice-studio.lua"));
        QVERIFY(generated.open(QIODevice::ReadOnly));
        QVERIFY(generated.readAll().contains("gaps_out=0"));
        window->setProperty("page",0);
        QTest::qWait(50);
        for(const auto &id: {"active-Outline","link-None","label-1"}) {
            auto *choice=item(window->contentItem(),id);
            QVERIFY2(choice,id);
            QTest::mouseClick(window,Qt::LeftButton,Qt::NoModifier,choice->mapToScene(choice->boundingRect().center()).toPoint());
        }
        QTRY_COMPARE(backend.read("live").value("active").toString(),QString("Outline"));
        QCOMPARE(backend.read("live").value("link").toString(),QString("None"));
        QCOMPARE(backend.read("live").value("label").toString(),QString("1"));
        QTest::keyClick(window, Qt::Key_Z,Qt::ControlModifier);
        QTRY_COMPARE(backend.read("live").value("label").toString(),QString("01"));
        QTest::keyClick(window, Qt::Key_S,Qt::ControlModifier);
        QCOMPARE(backend.read("saved").value("active").toString(),QString("Outline"));
        QTest::keyClick(window, Qt::Key_Space);
        QCOMPARE(window->property("slot").toInt(),1);
        auto cfg = [&]() {return window->property("cfg").value<QJSValue>().toVariant().toMap();};
        QVERIFY(write(dir.filePath("omarchy/shell.toml"),"[bar]\nsize-horizontal = 32\nbackground = \"#060b13\"\ntext = \"#c8d9e8\"\nactive = \"#f6ae98\"\n[menu]\ntext = \"#abcdef\"\n"));
        window->setProperty("page",4);
        auto *liveDesktop = item(window->contentItem(),"live-desktop");
        QVERIFY(liveDesktop);
        const auto toggleLive = [&] {
            QTest::mouseClick(window,Qt::LeftButton,Qt::NoModifier,
                              liveDesktop->mapToScene(liveDesktop->boundingRect().center()).toPoint());
        };
        toggleLive();
        QVERIFY(!window->property("live").toBool());
        QTest::keyClick(window,Qt::Key_P,Qt::ControlModifier);
        QTest::qWait(350);
        auto *scheme=item(window->contentItem(),"palette-1");
        QVERIFY(scheme);
        QTest::mouseClick(window,Qt::LeftButton,Qt::NoModifier,scheme->mapToScene(scheme->boundingRect().center()).toPoint());
        QTRY_COMPARE(cfg().value("accent").toString(),QString("#89b4fa"));
        QCOMPARE(backend.read("live").value("active").toString(),QString("Outline"));
        QFile bar(dir.filePath("omarchy/shell.toml"));
        QVERIFY(bar.open(QIODevice::ReadOnly));
        auto contents=bar.readAll();
        QVERIFY(contents.contains("#060b13") && contents.contains("#abcdef"));
        QFile border(dir.filePath("hypr/rice-studio.lua"));
        QVERIFY(border.open(QIODevice::ReadOnly));
        QVERIFY(!border.readAll().contains("active_border"));
        QTest::qWait(550);
        QVERIFY(!backend.recoveryNeeded());
        toggleLive();
        QVERIFY(window->property("live").toBool());
        QTRY_VERIFY(window->property("previewed").toBool());
        QVERIFY(backend.recoveryNeeded());
        QCOMPARE(backend.currentTheme()["colors"].toMap()["accent"].toString(),QString("#89b4fa"));
        QVERIFY(!backend.read("live").contains("accent"));
        toggleLive();
        QTRY_VERIFY(!backend.recoveryNeeded());
        QTRY_VERIFY(window->property("action").toString().isEmpty());
        QCOMPARE(backend.currentTheme()["colors"].toMap()["accent"].toString(),QString("#96d9de"));
        QCOMPARE(cfg().value("accent").toString(),QString("#89b4fa"));
        toggleLive();
        QTRY_VERIFY(window->property("previewed").toBool());

        QTest::qWait(350);
        QVERIFY(!QFile::exists(dir.filePath("omarchy/themes/rice-studio/colors.toml")));
        QTest::keyClick(window,Qt::Key_P,Qt::ControlModifier);
        QTest::qWait(350);
        auto *tokyo=item(window->contentItem(),"palette-2");
        QVERIFY(tokyo);
        QTest::mouseClick(window,Qt::LeftButton,Qt::NoModifier,tokyo->mapToScene(tokyo->boundingRect().center()).toPoint());
        QTest::qWait(350);
        QTRY_COMPARE(cfg().value("accent").toString(),QString("#7aa2f7"));
        QCOMPARE(cfg().value("bar.background").toString(),QString("#1a1b26"));
        QTest::keyClick(window,Qt::Key_S,Qt::ControlModifier);
        QTRY_VERIFY(!window->property("dirty").toBool());
        QVERIFY(!backend.recoveryNeeded());
        QVERIFY(!backend.read("saved").contains("baseSurface"));
        QFile palette(original);
        QVERIFY(palette.open(QIODevice::ReadOnly));
        const auto toml=palette.readAll();
        QVERIFY(toml.contains("accent = \"#7aa2f7\""));
        QVERIFY(toml.contains("bright_magenta = "));
        QVERIFY(toml.contains("mode = \"dark\""));
        bar.close();
        QVERIFY(bar.open(QIODevice::ReadOnly));
        QCOMPARE(bar.readAll(),contents);
        window->setProperty("page",0);
        const auto workshopState = dir.filePath(".local/state/omarchy/current");
        QVERIFY(QDir().mkpath(workshopState + "/theme/backgrounds"));
        QVERIFY(write(workshopState + "/theme.name", "night"));
        QTest::keyClick(window,Qt::Key_Up,Qt::ControlModifier);
        QCOMPARE(window->property("page").toInt(),7);
        const auto workshop = window->findChild<QObject *>("workshop");
        QVERIFY(workshop);
        QCOMPARE(workshop->property("section").toInt(), 0);
        QTRY_VERIFY(!workshop->property("busy").toBool());
        QVERIFY(!window->property("supportsVariations").toBool());
        QImage sampleWallpaper(64, 36, QImage::Format_RGB32);
        sampleWallpaper.fill(Qt::darkBlue);
        const auto backgroundPath = workshopState + "/theme/backgrounds/sky.png";
        QVERIFY(sampleWallpaper.save(backgroundPath));
        QVERIFY(QFile::link(backgroundPath, workshopState + "/background"));
        QTRY_COMPARE(workshop->property("backgrounds").toList().size(), 1);
        QTRY_VERIFY(!workshop->property("busy").toBool());
        const auto previousDraft = cfg();
        for (int i = 0; i < 5; ++i) {
            QTest::keyClick(window, Qt::Key(Qt::Key_1 + i), Qt::ControlModifier);
            QCOMPARE(workshop->property("section").toInt(), i);
            if (i == 0) {
                QTRY_VERIFY(item(window->contentItem(), "theme-wallpaper-0"));
                auto *draftFilter = item(window->contentItem(), "library-filter-2");
                QVERIFY(draftFilter && QMetaObject::invokeMethod(draftFilter, "click"));
                QCOMPARE(workshop->property("library").toList().size(), 0);
                auto *allFilter = item(window->contentItem(), "library-filter-0");
                QVERIFY(allFilter && QMetaObject::invokeMethod(allFilter, "click"));
                QTRY_VERIFY(item(window->contentItem(), "delete-theme-wallpaper-0"));
                QVERIFY(!item(window->contentItem(), "delete-theme-wallpaper-0")->isVisible());
                QVERIFY(sampleWallpaper.save(workshopState + "/theme/backgrounds/second.png"));
                QTRY_COMPARE(workshop->property("backgrounds").toList().size(), 2);
                QTRY_VERIFY(!workshop->property("busy").toBool());
                auto *tile = item(window->contentItem(), "theme-wallpaper-1");
                QVERIFY(tile);
                QTest::qWait(80);
                QTest::mouseMove(window, tile->mapToScene(tile->boundingRect().center()).toPoint());
                QTRY_VERIFY(!workshop->property("hoveredAsset").toMap().isEmpty());
                QVERIFY(workshop->property("selected").toMap().isEmpty());
                QTest::mouseMove(window, QPoint(3, 3));
                QVERIFY(!workshop->property("hoveredAsset").toMap().isEmpty());
                QTRY_VERIFY(workshop->property("hoveredAsset").toMap().isEmpty());
                auto *trash = item(window->contentItem(), "delete-theme-wallpaper-0");
                QVERIFY(trash && trash->isVisible() && QMetaObject::invokeMethod(trash, "click"));
                auto *removeWallpaper = window->findChild<QObject *>("delete-workshop-dialog");
                QTRY_VERIFY(removeWallpaper->property("opened").toBool());
                QVERIFY(QMetaObject::invokeMethod(removeWallpaper, "accept"));
                QTRY_VERIFY(workshop->property("editedWallpapers").toBool());
                QTRY_VERIFY(!workshop->property("busy").toBool());
                QVERIFY(workshop->property("themeLabel").toString().contains("Edited"));
                QVERIFY(item(window->contentItem(), "restore-originals")->isVisible());
                QTRY_VERIFY(!removeWallpaper->property("visible").toBool());
                QTest::keyClick(window, Qt::Key_B, Qt::ControlModifier);
                auto *brief = window->findChild<QObject *>("workshop-brief");
                QTRY_VERIFY(brief && brief->property("opened").toBool());
                QVERIFY(!brief->property("propertiesMode").toBool());
                auto *share = item(window->contentItem(), "share-Palette");
                auto *expand = item(window->contentItem(), "expand-Palette");
                auto *properties = item(window->contentItem(), "context-properties");
                QVERIFY(share && expand && properties);
                QVERIFY(QMetaObject::invokeMethod(share, "click"));
                QVERIFY(!share->property("checked").toBool());
                QVERIFY(QMetaObject::invokeMethod(expand, "click"));
                QCOMPARE(expand->property("text").toString(), QString("Collapse"));
                QVERIFY(QMetaObject::invokeMethod(properties, "click"));
                QVERIFY(brief->property("propertiesMode").toBool());
                QVERIFY(!share->property("checked").toBool());
                QVERIFY(QMetaObject::invokeMethod(expand, "click"));
                QTest::keyClick(window, Qt::Key_Escape);
                QTRY_VERIFY(!brief->property("visible").toBool());
            }
            if (i == 1) {
                auto *editor = item(window->contentItem(), "workshop-editor");
                QVERIFY(editor);
                QTest::qWait(80);
                QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                                  editor->mapToScene(editor->boundingRect().center()).toPoint());
                QTRY_VERIFY(editor->hasActiveFocus());
                QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
                QTest::keyClick(window, Qt::Key_X);
                QTest::keyClick(window, Qt::Key_Return);
                QTest::keyClick(window, Qt::Key_Y);
                QCOMPARE(editor->property("text").toString(), QString("x\ny"));
                auto *naming = window->findChild<QObject *>("creation-dialog");
                QVERIFY(naming);
                QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
                QTRY_VERIFY(naming->property("opened").toBool());
                QTest::keyClick(window, Qt::Key_Escape);
                QTRY_VERIFY(!naming->property("visible").toBool());
                QVERIFY(!workshop->property("busy").toBool());
                QCOMPARE(editor->property("text").toString(), QString("x\ny"));
                QVERIFY(QMetaObject::invokeMethod(workshop, "saveArt", Q_ARG(QVariant, true)));
                QTRY_VERIFY(naming->property("opened").toBool());
                auto *name = item(window->contentItem(), "creation-name");
                QVERIFY(name && name->hasActiveFocus());
                name->setProperty("text", "Night sky");
                QTest::keyClick(window, Qt::Key_Return);
                QCOMPARE(workshop->property("processingName").toString(), QString("Night sky"));
                QTRY_VERIFY(!workshop->property("busy").toBool());
                QTRY_VERIFY(!naming->property("visible").toBool());
                QVERIFY(workshop->property("processingName").toString().isEmpty());
                auto *apply = item(window->contentItem(), "workshop-apply");
                QVERIFY(apply && apply->isEnabled());
                QVERIFY(QMetaObject::invokeMethod(apply, "click"));
                QTRY_VERIFY(!workshop->property("busy").toBool());
                QCOMPARE(lines(dir.filePath(".config/omarchy/branding/screensaver.txt")), 2);
                QVERIFY(!QFile::exists(dir.filePath(".config/omarchy/branding/about.txt")));
                const QDir gallery(dir.filePath("data/ricestudio/workshop/gallery"));
                const auto ids = gallery.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
                QCOMPARE(ids.size(), 1);
                auto *remove = item(window->contentItem(), "delete-draft-" + ids.first());
                QVERIFY(remove && QMetaObject::invokeMethod(remove, "click"));
                auto *dialog = window->findChild<QObject *>("delete-workshop-dialog");
                QTRY_VERIFY(dialog && dialog->property("opened").toBool());
                QVERIFY(QMetaObject::invokeMethod(dialog, "accept"));
                QTRY_VERIFY(!workshop->property("busy").toBool());
                QTRY_VERIFY(!dialog->property("visible").toBool());
                QVERIFY(!apply->isEnabled());
                QVERIFY(!QFile::exists(gallery.filePath(ids.first() + "/assets.json")));
                auto *undo = item(window->contentItem(), "undo-delete-draft");
                QVERIFY(undo && QMetaObject::invokeMethod(undo, "click"));
                QTRY_VERIFY(!workshop->property("busy").toBool());
                QVERIFY(QFile::exists(gallery.filePath(ids.first() + "/assets.json")));
                QCOMPARE(lines(dir.filePath(".config/omarchy/branding/screensaver.txt")), 2);
            }
            QTest::keyClick(window, Qt::Key_Escape);
            QCOMPARE(workshop->property("section").toInt(), i);
            QVERIFY(!workshop->property("more").toBool());
        }
        QCOMPARE(cfg(), previousDraft);
        QTest::keyClick(window,Qt::Key_Up,Qt::ControlModifier);
        QCOMPARE(window->property("page").toInt(),4);
        QTest::keyClick(window,Qt::Key_Down,Qt::ControlModifier);
        QTRY_VERIFY(!workshop->property("busy").toBool());
        QTest::keyClick(window,Qt::Key_Down,Qt::ControlModifier);
        QCOMPARE(window->property("page").toInt(),0);
        QCOMPARE(workshop->property("section").toInt(), 4);
        QCOMPARE(backend.read("preferences").value("workshopTool").toString(), QString("matching-set"));
        {
            QQmlComponent main(&engine, QUrl("qrc:/Main.qml"));
            QScopedPointer<QObject> reopened(main.create());
            QVERIFY2(reopened, qPrintable(main.errorString()));
            auto *restored = reopened->findChild<QObject *>("workshop");
            QVERIFY(restored);
            QCOMPARE(restored->property("section").toInt(), 4);
        }
        window->requestActivate();
        auto click = [&](const QString &id) {
            auto *control = item(window->contentItem(),id);
            QVERIFY2(control,qPrintable(id));
            QTest::mouseClick(window,Qt::LeftButton,Qt::NoModifier,
                              control->mapToScene(control->boundingRect().center()).toPoint());
        };
        QTest::qWait(80);
        QTest::keyClick(window,Qt::Key_G,Qt::ControlModifier);
        QTRY_VERIFY(item(window->contentItem(), "style-preview-0"));
        QTest::keyClick(window,Qt::Key_Escape);
        click("label-1");
        click("pin-label");
        click("pin-active");
        click("pin-link");
        click("preset-Roman");
        QTRY_COMPARE(backend.read("live").value("_pins").toString(),QString("active,label,link"));
        auto before=backend.read("live");
        QCOMPARE(before.value("label").toString(),QString("1"));
        QCOMPARE(before.value("active").toString(),QString("Outline"));
        QCOMPARE(before.value("link").toString(),QString("None"));
        click("explore");
        QTest::qWait(45);
        QVERIFY(window->property("exploring").toBool());
        click("variation-settings");
        auto *variationSettings = window->findChild<QObject *>("variation-settings-dialog");
        QVERIFY(variationSettings);
        QTRY_VERIFY(variationSettings->property("visible").toBool());
        QVERIFY(item(window->contentItem(), "vary-Labels"));
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!variationSettings->property("visible").toBool());
        click("more");
        QTRY_VERIFY(item(window->contentItem(), "tile-1")->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_Down);
        QCOMPARE(window->property("candidateIndex").toInt(), 3);
        QTest::qWait(160);
        QCOMPARE(backend.read("live"),before);
        click("tile-1");
        QTest::qWait(160);
        QCOMPARE(backend.read("live"),before);
        click("keep-variation");
        QTRY_VERIFY(backend.read("live").value("_variant").toInt()>3);
        const auto after=backend.read("live");
        for(const auto &key: {"active","label","link","accent","bar.background","travel"})
            QCOMPARE(after.value(key),before.value(key));
        QTest::keyClick(window,Qt::Key_Z,Qt::ControlModifier);
        QTRY_COMPARE(backend.read("live"),before);
        QTest::keyClick(window,Qt::Key_Z,Qt::ControlModifier|Qt::ShiftModifier);
        QTRY_COMPARE(backend.read("live"),after);
        auto *compare=item(window->contentItem(),"compare");
        QVERIFY(compare);
        auto center=compare->mapToScene(compare->boundingRect().center()).toPoint();
        QTest::mousePress(window,Qt::LeftButton,Qt::NoModifier,center);
        QTest::qWait(160);
        QCOMPARE(backend.read("live"),after);
        QTest::mouseRelease(window,Qt::LeftButton,Qt::NoModifier,center);
        QTest::keyClick(window,Qt::Key_S,Qt::ControlModifier);
        auto persisted = after;
        QVERIFY(!persisted.take("show").toBool());
        QCOMPARE(backend.read("saved"),persisted);
        auto *gap=item(window->contentItem(),"slider-gap");
        QVERIFY(gap);
        const auto start=gap->mapToScene(QPointF(gap->width()*0.25,gap->height()/2)).toPoint();
        QTest::mousePress(window,Qt::LeftButton,Qt::NoModifier,start);
        for(int dx=10;dx<=100;dx+=10)
            QTest::mouseMove(window,start+QPoint(dx,0),10);
        QTest::mouseRelease(window,Qt::LeftButton,Qt::NoModifier,start+QPoint(100,0));
        QTRY_VERIFY(backend.read("live").value("gap")!=after.value("gap"));
        QTest::keyClick(window,Qt::Key_Z,Qt::ControlModifier);
        QTRY_COMPARE(backend.read("live"),after);
        for (int index = 0; index < 5; ++index) {
            click("save-component");
            QTRY_VERIFY(window->findChild<QObject *>("save-preset-dialog")->property("opened").toBool());
            QTRY_VERIFY(item(window->contentItem(), "component-name") &&
                        item(window->contentItem(), "component-name")->hasActiveFocus());
            QTest::keyClick(window, static_cast<Qt::Key>(Qt::Key_A + index));
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_COMPARE(backend.read("components")["0"].toList().size(), index + 1);
            QTRY_VERIFY(!window->findChild<QObject *>("save-preset-dialog")->property("visible").toBool());
        }
        QTRY_VERIFY(item(window->contentItem(), "preset-e"));
        QVERIFY(!item(window->contentItem(), "preset-a"));
        click("more-components");
        QTRY_VERIFY(item(window->contentItem(), "saved-component-4"));
        QTRY_VERIFY(item(window->contentItem(), "default-component-0"));
        QTest::qWait(200);
        click("preset-filter-1");
        QTRY_VERIFY(!item(window->contentItem(), "saved-component-0"));
        QVERIFY(item(window->contentItem(), "default-component-0"));
        click("preset-filter-2");
        QTRY_VERIFY(!item(window->contentItem(), "default-component-0"));
        QTRY_VERIFY(item(window->contentItem(), "saved-component-0"));
        QTest::qWait(100);
        click("delete-component-0");
        QTRY_VERIFY(item(window->contentItem(), "confirm-delete"));
        QTest::qWait(200);
        click("confirm-delete");
        QTRY_COMPARE(backend.read("components")["0"].toList().size(), 4);
        QTRY_VERIFY(item(window->contentItem(), "saved-component-3"));
        QTest::qWait(300);
        click("saved-component-3");
        QTRY_VERIFY(!window->findChild<QObject *>("component-library")->property("visible").toBool());
        const auto shellFile = dir.filePath("omarchy/shell.json");
        const auto windowConfig = dir.filePath("hypr/rice-studio.lua");
        const auto readOverrides = [&]() {
            QFile file(windowConfig);
            return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray{};
        };
        const auto originalOverrides = readOverrides();
        window->setProperty("page", 6);
        QTest::qWait(80);
        QVERIFY(!item(window->contentItem(), "explore")->isVisible());
        QTest::keyClick(window, Qt::Key_J, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_G, Qt::ControlModifier);
        QVERIFY(!window->property("gallery").toBool());
        for (const QString &effect : QStringList{"Blur", "Shadow", "Glow"}) {
            click("effect-" + effect);
            QTest::qWait(60);
            click(effect.toLower() + ".mode-On");
            QTRY_VERIFY(readOverrides().contains(effect.toLower().toUtf8() + "={enabled=true"));
        }
        QVERIFY(readOverrides().contains("render_power=3"));
        QVERIFY(readOverrides().contains("offset={0,6}"));
        QVERIFY(readOverrides().contains("variant=0"));
        QCOMPARE(cfg()["glow.source"].toString(), QString("System accent"));
        QVERIFY(readOverrides().contains("accent%s*="));
        const auto glowSwatch = [&]() {
            auto *picker = item(window->contentItem(), "picker-glow.color");
            return picker ? picker->property("text").toString() : QString();
        };
        QTRY_COMPARE(glowSwatch(), cfg()["accent"].toString());
        click("glow.source-Border");
        QTRY_VERIFY(readOverrides().contains("muted%s*="));
        QTRY_COMPARE(glowSwatch(), cfg()["edgeColor"].toString());
        click("glow.source-Custom");
        QTRY_VERIFY(readOverrides().contains("rgba(8b71ffa6)"));
        QCOMPARE(glowSwatch(), QString("#8b71ff"));
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(readOverrides().contains("muted%s*="));
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(readOverrides().contains("accent%s*="));
        click("glow.mode-Off");
        QTRY_VERIFY(readOverrides().contains("glow={enabled=false}"));
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(readOverrides().contains("glow={enabled=true"));
        for (int step = 0; step < 3; ++step)
            QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(readOverrides(), originalOverrides);
        window->setProperty("page", 1);
        QTest::qWait(80);
        click("bar.effect-glassy");
        QTRY_COMPARE(backend.currentBar()["bar.background-alpha"].toInt(), 60);
        auto *tint = item(window->contentItem(), "slider-bar.background-alpha");
        QVERIFY(tint);
        QCOMPARE(tint->property("to").toInt(), 60);
        QTRY_VERIFY(readOverrides().contains("^omarchy-bar$"));
        QCOMPARE(backend.currentBar()["bar.effect"].toString(), QString("glassy"));
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(readOverrides(), originalOverrides);
        QTRY_COMPARE(backend.currentBar()["bar.effect"].toString(), QString("none"));
        const auto windowConfigBeforeWidgets = QFileInfo(windowConfig).lastModified();
        const auto readShell = [&]() {
            QFile file(shellFile);
            return file.open(QIODevice::ReadOnly)
                ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject{};
        };
        const auto shellLayout = [&]() { return readShell()["bar"].toObject()["layout"].toObject(); };
        const QJsonValue tray = shellLayout()["tray"];
        window->setProperty("page", 1);
        QTest::qWait(60);
        const auto *audioIcon = item(window->contentItem(), "bar-icon-omarchy.audio");
        QVERIFY(audioIcon && audioIcon->isVisible() && audioIcon->width() > 0);
        QCOMPARE(QFontInfo(audioIcon->property("font").value<QFont>()).family(), QString("Rice Studio Icons"));
        click("pick-bar-zone-center");
        QTRY_COMPARE(window->property("page").toInt(), 5);
        QCOMPARE(window->property("widgetZone").toString(), QString("center"));
        auto *clock = item(window->contentItem(), "bar-clock-format");
        QVERIFY(clock && clock->isVisible());
        QTRY_VERIFY(item(window->contentItem(), "widget-setting-formatAlt"));
        QTest::qWait(100);
        click("bar-zone-left");
        QTest::qWait(60);
        auto *touchscreen = QTest::createTouchDevice();
        const auto dragWidget = [&](const QString &prefix, int from, int to, bool cancel) {
            auto *source = item(window->contentItem(), prefix + QString::number(from));
            auto *target = item(window->contentItem(), prefix + QString::number(to));
            QVERIFY(source && target);
            const auto start = source->mapToScene(source->boundingRect().center()).toPoint();
            const auto end = target->mapToScene(target->boundingRect().center()).toPoint();
            const auto before = cfg();
            const bool touch = prefix == "expanded-widget-" && !cancel;
            if (touch) {
                QTest::touchEvent(window, touchscreen).press(0, start, window);
                QTest::qWait(380);
            } else {
                QTest::mousePress(window, Qt::LeftButton, Qt::NoModifier, start);
            }
            for (int step = 1; step <= 10; ++step) {
                const auto point = start + (end - start) * step / 10;
                if (touch)
                    QTest::touchEvent(window, touchscreen).move(0, point, window);
                else
                    QTest::mouseMove(window, point);
                QTest::qWait(18);
            }
            QCOMPARE(cfg(), before);
            if (cancel)
                QTest::keyClick(window, Qt::Key_Escape);
            if (touch)
                QTest::touchEvent(window, touchscreen).release(0, end, window);
            else
                QTest::mouseRelease(window, Qt::LeftButton, Qt::NoModifier, end);
            QTest::qWait(160);
        };
        const auto originalLayout = cfg()["bar.layout"];
        dragWidget("expanded-widget-", 0, 2, true);
        QCOMPARE(cfg()["bar.layout"], originalLayout);
        dragWidget("expanded-widget-", 0, 2, false);
        QCOMPARE(shellLayout()["left"].toArray().at(2).toObject()["id"].toString(), QString("omarchy.menu"));
        dragWidget("bar-widget-", 2, 0, false);
        QCOMPARE(cfg()["bar.layout"], originalLayout);
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QVERIFY(cfg()["bar.layout"] != originalLayout);
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(cfg()["bar.layout"], originalLayout);
        QTest::qWait(160);
        click("expanded-widget-1");
        QCOMPARE(window->property("widgetIndex").toInt(), 1);
        click("bar-zone-center");
        QTest::qWait(60);
        click("bar-clock-format");
        QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
        for (const char character : QByteArray("HH:mm:ss"))
            QTest::keyClick(window, character);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_COMPARE(shellLayout()["center"].toArray().at(0).toObject()["format"].toString(), QString("HH:mm:ss"));
        click("bar-move-zone");
        QTest::keyClick(window, Qt::Key_Home);
        QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_COMPARE(window->property("widgetZone").toString(), QString("left"));
        QTRY_VERIFY(shellLayout()["center"].toArray().isEmpty());
        QTRY_COMPARE(shellLayout()["left"].toArray().at(3).toObject()["format"].toString(), QString("HH:mm:ss"));
        QTest::qWait(150);
        click("bar-move-earlier");
        QTRY_COMPARE(shellLayout()["left"].toArray().at(2).toObject()["id"].toString(), QString("omarchy.clock"));
        click("bar-move-later");
        QTRY_COMPARE(shellLayout()["left"].toArray().at(3).toObject()["id"].toString(), QString("omarchy.clock"));
        click("bar-toggle-visibility");
        QTRY_COMPARE(shellLayout()["left"].toArray().count(), 3);
        click("bar-zone-hidden");
        click("bar-widget-0");
        click("bar-toggle-visibility");
        QTRY_COMPARE(shellLayout()["left"].toArray().at(3).toObject()["format"].toString(), QString("HH:mm:ss"));
        QCOMPARE(shellLayout()["left"].toArray().at(3).toObject()["formatAlt"].toString(), QString("dddd"));
        for (int i = 0; i < 6; ++i)
            QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(shellLayout()["center"].toArray().at(0).toObject()["format"].toString(), QString("HH:mm"));
        QCOMPARE(shellLayout()["left"].toArray().count(), 3);
        QVERIFY(shellLayout()["left"].toArray().at(0).toObject()["testOption"].toBool());
        QCOMPARE(shellLayout()["tray"], tray);
        QCOMPARE(readShell()["external"].toObject()["key"].toInt(),42);
        QCOMPARE(QFileInfo(windowConfig).lastModified(), windowConfigBeforeWidgets);

        const auto candidates = [&]() {
            return window->property("candidates").value<QJSValue>().toVariant().toList();
        };
        for (const QSize size : {QSize(850, 580), QSize(1440, 900)}) {
            window->resize(size);
            QTest::qWait(50);
            for (int page = 0; page < 5; ++page) {
                window->setProperty("page", page);
                const auto baseline = cfg();
                const auto shown = [&]() { return window->property("shown").value<QJSValue>().toVariant().toMap(); };
                const auto hover = [&](QQuickItem *tile) {
                    QTest::mouseMove(window, tile->mapToScene(tile->boundingRect().center()).toPoint());
                };
                if (page < 4) {
                    QTest::keyClick(window, Qt::Key_G, Qt::ControlModifier);
                    QTRY_VERIFY(item(window->contentItem(), "tile-0"));
                    QTRY_VERIFY(item(window->contentItem(), "tile-0")->hasActiveFocus());
                    auto *option = item(window->contentItem(), "tile-2");
                    QTest::qWait(100);
                    QTest::mouseMove(window, QPoint(12, 12));
                    hover(option);
                    QTRY_COMPARE(shown(), option->property("sample").value<QJSValue>().toVariant().toMap());
                    if (page == 3)
                        QTRY_VERIFY(item(window->contentItem(), "window-specimen")->property("playing").toBool());
                    QTest::keyClick(window, Qt::Key_Right);
                    QTRY_VERIFY(item(window->contentItem(), "tile-3")->hasActiveFocus());
                    QTest::keyClick(window, Qt::Key_Up);
                    QTRY_VERIFY(item(window->contentItem(), "tile-1")->hasActiveFocus());
                    QCOMPARE(cfg(), baseline);
                    QTest::keyClick(window, Qt::Key_Escape);
                    QTRY_COMPARE(shown(), baseline);
                }
                QTest::keyClick(window, Qt::Key_J, Qt::ControlModifier);
                QTRY_COMPARE(candidates().count(), 9);
                QTRY_VERIFY(item(window->contentItem(), "tile-9")->mapToScene(QPointF()).y() >
                            item(window->contentItem(), "tile-1")->mapToScene(QPointF()).y());
                const auto *specimen = item(window->contentItem(), "shared-specimen");
                QVERIFY(specimen && specimen->isVisible());
                const auto specimenBounds = specimen->mapRectToScene(specimen->boundingRect());
                QSet<QPair<int, int>> positions;
                for (int index = 1; index <= 9; ++index) {
                    const auto *tile = item(window->contentItem(), "tile-" + QString::number(index));
                    QVERIFY(tile && tile->isVisible());
                    const auto bounds = tile->mapRectToScene(tile->boundingRect());
                    QVERIFY2(QRectF(QPointF(), size).contains(bounds),
                             qPrintable(QString("page %1, tile %2 at %3,%4").arg(page).arg(index).arg(bounds.x()).arg(bounds.y())));
                    QVERIFY(specimenBounds.bottom() < bounds.top());
                    positions.insert({qRound(bounds.x()), qRound(bounds.y())});
                    if (index > 3) {
                        const auto *above = item(window->contentItem(), "tile-" + QString::number(index - 3));
                        QCOMPARE(bounds.x(), above->mapToScene(QPointF()).x());
                        QVERIFY(bounds.y() > above->mapToScene(QPointF()).y());
                    }
                }
                auto *variation = item(window->contentItem(), "tile-5");
                QTest::qWait(80);
                hover(variation);
                QTRY_COMPARE(shown(), variation->property("sample").value<QJSValue>().toVariant().toMap());
                QCOMPARE(cfg(), baseline);
                QTest::mouseMove(window, QPoint(12, 12));
                QTRY_COMPARE(shown(), baseline);
                item(window->contentItem(), "tile-1")->forceActiveFocus();
                QCOMPARE(positions.size(), 9);
                QTRY_VERIFY(item(window->contentItem(), "tile-1")->hasActiveFocus());
                QTest::keyClick(window, Qt::Key_Right);
                QCOMPARE(window->property("candidateIndex").toInt(), 1);
                QTest::keyClick(window, Qt::Key_Down);
                QCOMPARE(window->property("candidateIndex").toInt(), 4);
                QTest::keyClick(window, Qt::Key_Up);
                QTest::keyClick(window, Qt::Key_Return);
                QCOMPARE(window->property("candidateIndex").toInt(), 1);
                if (page == 4 && size.width() == 850) {
                    click("variation-settings");
                    QTRY_VERIFY(variationSettings->property("visible").toBool());
                    QTest::qWait(200);
                    auto *preserve = item(window->contentItem(), "preserve-color");
                    QVERIFY(preserve && preserve->property("checked").toBool());
                    click("preserve-color");
                    QVERIFY(!backend.read("preferences")["variations"].toMap()["4"].toMap()["preserve"].toBool());
                    click("preserve-color");
                    QVERIFY(backend.read("preferences")["variations"].toMap()["4"].toMap()["preserve"].toBool());
                    QTest::keyClick(window, Qt::Key_Escape);
                    QTRY_VERIFY(!variationSettings->property("visible").toBool());
                    QTRY_VERIFY(item(window->contentItem(), "tile-1")->hasActiveFocus());
                    QTest::keyClick(window, Qt::Key_Right);
                }
                const auto draft = cfg();
                const auto preview = window->property("shown").value<QJSValue>().toVariant().toMap();
                QVERIFY(preview != draft);
                QTest::keyClick(window, Qt::Key_C);
                QVERIFY(window->property("comparing").toBool());
                QCOMPARE(window->property("shown").value<QJSValue>().toVariant().toMap(), draft);
                QTest::keyClick(window, Qt::Key_C);
                QTest::keyClick(window, Qt::Key_Escape);
            }
        }
        window->resize(1060, 748);
        window->setProperty("page", 1);
        QTest::keyClick(window, Qt::Key_J, Qt::ControlModifier);
        click("variation-settings");
        QTRY_VERIFY(variationSettings->property("visible").toBool());
        QTest::qWait(150);
        click("vary-Thickness");
        click("vary-Background");
        click("vary-Opacity");
        QTRY_COMPARE(candidates().count(), 1);
        QCOMPARE(candidates().first().toMap()["changes"].toList(), QVariantList{QString("bar.scale-with-font")});
        click("vary-Font scaling");
        QTRY_VERIFY(candidates().isEmpty());
        QCOMPARE(backend.read("preferences")["variations"].toMap()["1"].toMap()["range"].toString(), QString("Balanced"));
        click("vary-Font scaling");
        click("vary-Background");
        click("vary-Opacity");
        click("vary-Thickness");
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!variationSettings->property("visible").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!window->property("exploring").toBool());

        for(int i=1;i<5;i++){
            window->setProperty("page",i);
            QTest::qWait(60);
            if(i==4){
                click("mode-Light");
                QTRY_COMPARE(cfg().value("appearance").toString(),QString("Light"));
                QVERIFY(cfg().value("bar.background")!=cfg().value("baseSurface"));
                click("mode-Auto");
                QTRY_COMPARE(cfg().value("bar.background").toString(),QString("#1a1b26"));
            }
            auto pin=QStringList{"","bar.size-horizontal","corners","axis","baseAccent"}.at(i);
            click("pin-"+pin);
            QTest::qWait(180);
            auto baseline=backend.read("live");
            QVERIFY(backend.read("preferences").value("_pins").toString().split(",").contains(pin));
            QTest::keyClick(window,Qt::Key_J,Qt::ControlModifier);
            QTest::qWait(150);
            QVERIFY(window->property("exploring").toBool());
            QCOMPARE(backend.read("live"),baseline);
            click("tile-1");
            QTest::qWait(160);
            QCOMPARE(backend.read("live"),baseline);
            const auto beforeBar = readShell()["bar"].toObject();
            click("keep-variation");
            QTRY_VERIFY(backend.read("live").value("_variant"+QString::number(i)).toInt()>0);
            if (i == 1) {
                QCOMPARE(shellLayout(), beforeBar["layout"].toObject());
                QCOMPARE(readShell()["bar"].toObject()["position"], beforeBar["position"]);
                QCOMPARE(backend.currentBar()["bar.effect"], cfg()["bar.effect"]);
            }
            QCOMPARE(backend.read("live").value(pin),baseline.value(pin));
            QTest::keyClick(window,Qt::Key_Z,Qt::ControlModifier);
            auto restored = baseline;
            restored["_pins"] = backend.read("preferences").value("_pins");
            QTRY_COMPARE(backend.read("live"),restored);
            QCOMPARE(window->property("page").toInt(),i);
        }
        click("mode-Light");
        QTest::keyClick(window,Qt::Key_S,Qt::ControlModifier);
        QTRY_COMPARE(backend.currentTheme()["inputs"].toMap()["appearance"].toString(),QString("Light"));
        QTRY_VERIFY(window->property("action").toString().isEmpty());
        palette.close();
        QVERIFY(palette.open(QIODevice::ReadOnly));
        QVERIFY(palette.readAll().contains("mode = \"light\""));
        const auto savedAccent = backend.currentTheme()["colors"].toMap()["accent"];
        click("swatch-baseAccent");
        auto *colorDialog = window->findChild<QObject *>("palette-color-dialog");
        QVERIFY(colorDialog);
        QTRY_VERIFY(colorDialog->property("visible").toBool());
        QVERIFY(colorDialog->setProperty("selectedColor", QColor("#223344")));
        QTRY_COMPARE(cfg()["baseAccent"].toString(), QString("#223344"));
        QTest::qWait(800);
        QVERIFY(!backend.recoveryNeeded());
        QVERIFY(colorDialog->setProperty("selectedColor", QColor("#334455")));
        QTRY_COMPARE(cfg()["baseAccent"].toString(), QString("#334455"));
        QTest::qWait(800);
        QVERIFY(!backend.recoveryNeeded());
        QTRY_COMPARE(backend.currentTheme()["colors"].toMap()["accent"].toString(),
                     QString("#334455"));
        QTRY_VERIFY(window->property("action").toString().isEmpty());
        QVERIFY(QMetaObject::invokeMethod(colorDialog, "reject"));
        QTRY_VERIFY(!backend.recoveryNeeded());
        QTRY_VERIFY(window->property("action").toString().isEmpty());
        QCOMPARE(backend.currentTheme()["colors"].toMap()["accent"], savedAccent);
        QVERIFY(write(command, "#!/bin/sh\nexit 1\n"));
        click("mode-Dark");
        QTest::keyClick(window,Qt::Key_S,Qt::ControlModifier);
        QTRY_VERIFY(window->property("error").toString().contains("could not apply"));
        QCOMPARE(backend.currentTheme()["inputs"].toMap()["appearance"].toString(),QString("Light"));
        QVERIFY(window->property("dirty").toBool());
        QVERIFY(write(dir.filePath("current/theme.name"),"another-theme\n"));
        QTRY_COMPARE(window->property("activeSlug").toString(),QString("another-theme"));
        QCOMPARE(backend.read("drafts")["test-active"].toMap()["appearance"].toString(),QString("Dark"));
        QCOMPARE(cfg()["active"],after["active"]);
        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(RiceStudioTests)
#include "ricestudio_tests.moc"
