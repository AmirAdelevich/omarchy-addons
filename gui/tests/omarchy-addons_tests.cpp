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
    const QString menu = writeScript(directory + "/addons-menu.sh", script);
    // The window asks for updates after every list load; answer with none by
    // default, and let a test overwrite updates.json.
    writeScript(directory + "/check-updates.sh",
                "#!/bin/bash\ndir=\"$(cd \"$(dirname \"$0\")\" && pwd)\"\ncat \"$dir/updates.json\"\n");
    write(directory + "/updates.json",
          R"({"addon": {"installed": "9.9.9", "remote": "9.9.9", "available": false}, "items": [], "total": 0})");
    return menu;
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

    void togglingDoesNotResetTheListModel() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());
        QVERIFY(write(dir.path() + "/menu.json", menuJson().toUtf8()));

        Backend backend(dir.path(), dir.path() + "/sudo");
        QTRY_VERIFY(!backend.rows().isEmpty());
        // Let the read-only update check finish before counting rowsChanged.
        QTest::qWait(300);

        QSignalSpy rows(&backend, &Backend::rowsChanged);
        QSignalSpy selection(&backend, &Backend::selectionChanged);
        backend.toggle("11");
        QCOMPARE(rows.count(), 0);
        QCOMPARE(selection.count(), 1);
        QVERIFY(backend.selection().contains("11"));

        backend.selectNone();
        QCOMPARE(rows.count(), 0);
        QVERIFY(backend.selection().isEmpty());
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

    void findsUpdatesAndMarksTheRows() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());
        QVERIFY(write(dir.path() + "/menu.json", menuJson().toUtf8()));
        QVERIFY(write(dir.path() + "/updates.json",
                      R"({"addon": {"installed": "9.9.9", "remote": "10.0.0", "available": true},
                          "items": [{"key": "12", "label": "Code", "reason": "обновление пакета"}], "total": 2})"));

        Backend backend(dir.path(), dir.path() + "/sudo");
        QTRY_COMPARE(backend.updateCount(), 2);
        QVERIFY(backend.addonUpdate());

        bool marked = false;
        for (const QVariant &row : backend.rows()) {
            const QVariantMap map = row.toMap();
            if (map.value("key").toString() == "12")
                marked = map.value("updateAvailable").toBool();
        }
        QVERIFY(marked);
    }

    void windowLayoutWithSelectionAndPassword() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());
        QVERIFY(write(dir.path() + "/menu.json", R"menu({
  "name": "Omarchy Add-ons", "version": "1.33.0",
  "items": [
    {"key": "11", "section": "ПРОГРАММЫ", "label": "Google Chrome", "action": "program:chrome",
     "installable": true, "removable": true, "installed": true, "terminal": false},
    {"key": "12", "section": "ПРОГРАММЫ", "label": "Веб-приложения Google: Фото, Диск и Сообщения", "action": "program:webapps",
     "installable": true, "removable": true, "installed": false, "terminal": false},
    {"key": "13", "section": "ПРОГРАММЫ", "label": "КриптоПро CSP, CAdES и JaCarta", "action": "program:cryptopro",
     "installable": true, "removable": true, "installed": true, "terminal": false},
    {"key": "21", "section": "ПЛАГИНЫ", "label": "Fans: обороты вентиляторов MSI Katana", "action": "plugin:fans",
     "installable": true, "removable": true, "installed": true, "terminal": false},
    {"key": "310", "section": "НАСТРОЙКИ", "label": "Почта: подключить Яндекс и Gmail (himalaya)", "action": "setting:mail",
     "installable": true, "removable": false, "installed": true, "terminal": true},
    {"key": "113", "section": "ПРОГРАММЫ", "label": "Обновить всё", "action": "update:all",
     "installable": false, "removable": false, "installed": false, "terminal": false}
  ]
})menu"));
        QVERIFY(write(dir.path() + "/updates.json",
                      R"updates({"addon": {"installed": "1.33.0", "remote": "1.33.0", "available": false},
                          "items": [{"key": "13", "label": "КриптоПро", "reason": "обновление пакета"}], "total": 1})updates"));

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

        backend.savePassword("s3cret");
        QTRY_VERIFY(backend.passwordSaved());
        backend.toggle("11");
        backend.toggle("12");
        backend.toggle("21");
        QTRY_COMPARE(backend.selectedCount(), 3);
        QTest::qWait(150);

        const auto inside = [window](QQuickItem *item) {
            if (!item || !item->isVisible() || item->width() <= 0)
                return false;
            const QPointF origin = item->mapToScene(QPointF(0, 0));
            return origin.x() >= -1 && origin.y() >= -1
                && origin.x() + item->width() <= window->width() + 1
                && origin.y() + item->height() <= window->height() + 1;
        };

        auto *bannerButton = item(window->contentItem(), "updatesButton");
        QVERIFY(bannerButton);
        QVERIFY2(inside(bannerButton), "banner button is outside the window");
        auto *install = item(window->contentItem(), "installButton");
        QVERIFY(install);
        QVERIFY(install->property("enabled").toBool());
        QVERIFY2(inside(install), "install button is outside the window");

        for (const QString &key : QStringList{"11", "12", "13", "21", "310"}) {
            auto *label = item(window->contentItem(), "label-" + key);
            QVERIFY2(label, qPrintable("no label for " + key));
            QVERIFY2(label->width() > 120, qPrintable("label too narrow for " + key));
            auto *actions = item(window->contentItem(), "actions-" + key);
            QVERIFY2(actions, qPrintable("no actions for " + key));
            if (actions->width() <= 0)
                continue; // a row with nothing to press
            const QPointF labelEnd = label->mapToScene(QPointF(label->width(), 0));
            const QPointF actionsStart = actions->mapToScene(QPointF(0, 0));
            QVERIFY2(labelEnd.x() <= actionsStart.x() + 1, qPrintable("label overlaps buttons for " + key));
            QVERIFY2(inside(actions), qPrintable("buttons outside the window for " + key));
        }

        const QString shot = qEnvironmentVariable("OMARCHY_ADDONS_REVIEW");
        if (!shot.isEmpty())
            QVERIFY(window->grabWindow().save(shot));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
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
        QVERIFY(write(dir.path() + "/updates.json",
                      R"({"addon": {"installed": "9.9.9", "remote": "9.9.9", "available": false},
                          "items": [{"key": "12", "label": "Code", "reason": "обновление пакета"}], "total": 1})"));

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

        // Selecting a row must not rebuild the model: a reset would scroll the
        // list back to the first section.
        backend.toggle("11");
        QTest::qWait(100);
        auto *check = item(window->contentItem(), "check-11");
        QVERIFY(check);
        QVERIFY(check->property("checked").toBool());
        backend.selectNone();
        QTRY_VERIFY(!check->property("checked").toBool());
        QCOMPARE(backend.selectedCount(), 0);

        auto *field = item(window->contentItem(), "passwordField");
        QVERIFY(field);
        QVERIFY(field->property("visible").toBool());

        auto *install = item(window->contentItem(), "installButton");
        QVERIFY(install);
        QVERIFY(!install->property("enabled").toBool());

        QTRY_COMPARE(backend.updateCount(), 1);
        auto *banner = item(window->contentItem(), "updatesBanner");
        QVERIFY(banner);
        QVERIFY(banner->property("visible").toBool());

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

    // Модель пересобирается после проверки обновлений и после установки.
    // Пересборка — это сброс модели, и без сохранения позиции список прыгает
    // на первый блок: именно на это жаловались, «список уезжает наверх».
    void windowKeepsTheListWhereTheReaderLeftIt() {
        QTemporaryDir dir;
        QVERIFY(!fakeMenu(dir.path()).isEmpty());
        QVERIFY(!fakeSudo(dir.path()).isEmpty());

        const auto menu = [](int extra) {
            QString items;
            for (int i = 1; i <= 40 + extra; ++i) {
                const QString section = i <= 20 ? QStringLiteral("ПРОГРАММЫ") : QStringLiteral("НАСТРОЙКИ");
                items += QStringLiteral(
                             "    {\"key\": \"%1\", \"section\": \"%2\", \"label\": \"Пункт %1\","
                             " \"action\": \"program:p%1\", \"installable\": true,"
                             " \"removable\": true, \"installed\": false, \"terminal\": false},\n")
                             .arg(i)
                             .arg(section);
            }
            items.chop(2); // последняя запятая не нужна: JSON без неё
            return QByteArray("{\n  \"name\": \"Omarchy Add-ons\", \"version\": \"9.9.9\",\n  \"items\": [\n")
                + items.toUtf8() + "\n  ]\n}";
        };
        QVERIFY(write(dir.path() + "/menu.json", menu(0)));

        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path(), dir.path() + "/sudo");
        QTRY_VERIFY(!backend.rows().isEmpty());

        QQmlApplicationEngine engine;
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
        QTRY_VERIFY(list->property("contentHeight").toReal() > list->property("height").toReal() + 400);

        const qreal position = 300;
        list->setProperty("contentY", position);
        QTRY_COMPARE(qRound(list->property("contentY").toReal()), qRound(position));

        // Новый пункт в меню: окно перечитывает список и пересобирает модель.
        const int before = backend.rows().size();
        QVERIFY(write(dir.path() + "/menu.json", menu(1)));
        backend.refresh();
        QTRY_VERIFY(backend.rows().size() > before);
        QTRY_VERIFY2(qAbs(list->property("contentY").toReal() - position) < 1,
                     qPrintable(QStringLiteral("list jumped to %1 instead of %2")
                                    .arg(list->property("contentY").toReal())
                                    .arg(position)));

        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(OmarchyAddOnsTests)
#include "omarchy-addons_tests.moc"
