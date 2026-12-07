#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSet>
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

QString writeScript(const QString &path, const QByteArray &contents) {
    if (!write(path, contents))
        return {};
    QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return path;
}

QString readAll(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()) : QString();
}

// A menu that records the arguments it was called with and prints the list
// the window gets. It also proves the askpass helper answers with the saved
// password, the way sudo itself calls it.
QString fakeMenu(const QString &directory) {
    const QByteArray script =
        "#!/bin/bash\n"
        "dir=\"$(cd \"$(dirname \"$0\")\" && pwd)\"\n"
        "printf '%s\\n' \"$*\" >> \"$dir/calls.log\"\n"
        "if [ \"${1:-}\" = --json ]; then cat \"$dir/menu.json\"; exit 0; fi\n"
        "if [ -n \"${SUDO_ASKPASS:-}\" ]; then \"$SUDO_ASKPASS\" > \"$dir/askpass.out\"; fi\n"
        "printf 'ok\\n'\n";
    return writeScript(directory + "/addons-menu.sh", script);
}

QString fakeSudo(const QString &directory) {
    return writeScript(directory + "/sudo", "#!/bin/bash\nexit 0\n");
}

QString menuJson() {
    return R"({
  "name": "Omarchy Add-ons",
  "version": "9.9.9",
  "items": [
    {"key": "11", "section": "ПРОГРАММЫ", "label": "Chrome", "action": "program:chrome",
     "installable": true, "removable": true, "installed": false, "terminal": false},
    {"key": "12", "section": "ПРОГРАММЫ", "label": "Code", "action": "program:code",
     "installable": true, "removable": true, "installed": true, "terminal": false},
    {"key": "13", "section": "ПРОГРАММЫ", "label": "Telegram", "action": "program:telegram",
     "installable": true, "removable": true, "installed": true, "terminal": false},
    {"key": "113", "section": "ПРОГРАММЫ", "label": "Update", "action": "update:all",
     "installable": false, "removable": false, "installed": false, "terminal": false}
  ]
})";
}

// The window's item with this objectName. A ListView's delegates aren't QObject
// children of the window, so findChild never finds them; walk the items.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

QSet<QString> translatedStrings(const QString &folder) {
    QSet<QString> strings;
    static const QRegularExpression call("(?:qsTr|tr)\\(\"((?:[^\"\\\\]|\\\\.)*)\"");
    // Only the app's own sources: translator.cpp talks about qsTr() in comments.
    const QStringList sources{"Main.qml", "backend.cpp", "backend.h"};
    for (const QString &name : sources)
        for (auto it = call.globalMatch(readAll(folder + "/" + name)); it.hasNext();)
            strings.insert(it.next().captured(1));
    return strings;
}

QJsonObject catalog(const QString &path) {
    return QJsonDocument::fromJson(readAll(path).toUtf8()).object();
}

QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    return found;
}

} // namespace

class OmarchyAddOnsTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void menuBecomesRows() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());
        QVERIFY(write(dir.path() + "/menu.json", menuJson().toUtf8()));

        Backend backend(dir.path(), dir.path() + "/sudo");
        QTRY_VERIFY(!backend.rows().isEmpty());

        QCOMPARE(backend.version(), QString("9.9.9"));
        QCOMPARE(backend.rows().size(), 5);
        QCOMPARE(backend.rows().first().toMap().value("type").toString(), QString("header"));
        QCOMPARE(backend.installedCount(), 2);

        const QVariantMap update = backend.rows().last().toMap();
        QCOMPARE(update.value("key").toString(), QString("113"));
        QVERIFY(update.value("actionOnly").toBool());
        QVERIFY(update.value("update").toBool());
    }

    void selectingIsForInstallableItemsOnly() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());
        QVERIFY(write(dir.path() + "/menu.json", menuJson().toUtf8()));

        Backend backend(dir.path(), dir.path() + "/sudo");
        QTRY_VERIFY(!backend.rows().isEmpty());

        backend.toggle("11");
        backend.toggle("113");
        QCOMPARE(backend.selectedCount(), 1);
        backend.selectNone();
        QCOMPARE(backend.selectedCount(), 0);
    }

    void passwordIsCheckedOnceAndPassedThroughAskpass() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());
        QVERIFY(write(dir.path() + "/menu.json", menuJson().toUtf8()));

        Backend backend(dir.path(), dir.path() + "/sudo");
        QTRY_VERIFY(!backend.rows().isEmpty());
        QVERIFY(!backend.passwordSaved());

        backend.savePassword("s3cret");
        QTRY_VERIFY(backend.passwordSaved());

        backend.toggle("11");
        backend.toggle("13");
        backend.installSelected();
        QTRY_VERIFY(readAll(dir.path() + "/calls.log").contains("--install 11 13"));
        QTRY_VERIFY(QFile::exists(dir.path() + "/askpass.out"));
        QCOMPARE(readAll(dir.path() + "/askpass.out"), QString("s3cret"));
        QTRY_VERIFY(!backend.busy());
    }

    void refusesToRunWithoutThePassword() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());
        QVERIFY(write(dir.path() + "/menu.json", menuJson().toUtf8()));

        Backend backend(dir.path(), dir.path() + "/sudo");
        QTRY_VERIFY(!backend.rows().isEmpty());

        backend.toggle("11");
        backend.installSelected();
        QCOMPARE(backend.status(), QString("Enter the sudo password first"));
        QVERIFY(!readAll(dir.path() + "/calls.log").contains("--install"));
    }

    void removesTheSelectedItemsInOneBatch() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());
        QVERIFY(write(dir.path() + "/menu.json", menuJson().toUtf8()));

        Backend backend(dir.path(), dir.path() + "/sudo");
        QTRY_VERIFY(!backend.rows().isEmpty());
        backend.savePassword("s3cret");
        QTRY_VERIFY(backend.passwordSaved());

        backend.toggle("12");
        backend.toggle("13");
        backend.removeSelected();
        QTRY_VERIFY(readAll(dir.path() + "/calls.log").contains("--remove 12 13"));
    }

    void themeFallsBackWithoutOmarchy() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void catalogsCoverTheSources() {
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        const QSet<QString> used = translatedStrings(sources);
        const QJsonObject english = catalog(sources + "/i18n/en.json");
        const QJsonObject russian = catalog(sources + "/i18n/ru.json");

        QStringList problems;
        for (const QString &key : used) {
            if (!english.contains(key))
                problems << "missing from en.json: " + key;
            if (!russian.contains(key))
                problems << "missing from ru.json: " + key;
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));

        for (const QString &key : russian.keys()) {
            const QJsonValue englishValue = english.value(key);
            const QJsonValue russianValue = russian.value(key);
            if (!englishValue.isObject() && placeholders(russianValue.toString()) != placeholders(key))
                problems << key + ": placeholders differ";
            if (englishValue.isObject()) {
                const QJsonObject forms = russianValue.toObject();
                const QStringList categories{"one", "few", "many", "other"};
                for (const QString &category : categories)
                    if (forms.value(category).toString().isEmpty())
                        problems << key + ": missing the " + category + " form";
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowShowsTheListAndThePasswordRow() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());
        QVERIFY(write(dir.path() + "/menu.json", menuJson().toUtf8()));

        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path(), dir.path() + "/sudo");
        QTRY_VERIFY(!backend.rows().isEmpty());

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

        auto *list = item(window->contentItem(), "list");
        QVERIFY(list);
        QCOMPARE(list->property("count").toInt(), 5);

        auto *field = item(window->contentItem(), "passwordField");
        QVERIFY(field);
        QVERIFY(field->property("visible").toBool());

        auto *install = item(window->contentItem(), "installButton");
        QVERIFY(install);
        QVERIFY(!install->property("enabled").toBool());

        backend.savePassword("s3cret");
        QTRY_VERIFY(backend.passwordSaved());
        QTRY_VERIFY(!field->property("visible").toBool());

        backend.toggle("11");
        QTRY_VERIFY(install->property("enabled").toBool());

        auto *help = window->findChild<QObject *>("help");
        QVERIFY(help);
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(OmarchyAddOnsTests)
#include "omarchy-addons_tests.moc"
