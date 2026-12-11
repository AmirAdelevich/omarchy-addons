#include "backend.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QTimer>

namespace {

QString runtimeDirectory() {
    QString path = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (path.isEmpty())
        path = QDir::tempPath() + "/omarchy-addons-" + QString::number(QCoreApplication::applicationPid());
    return path + "/omarchy-addons";
}

} // namespace

Backend::Backend(const QString &repoDirectory, const QString &sudoProgram, QObject *parent)
    : QObject(parent),
      m_repoDirectory(repoDirectory.isEmpty() ? findRepoDirectory() : repoDirectory),
      m_sudo(sudoProgram.isEmpty() ? QStringLiteral("sudo") : sudoProgram) {
    refresh();
}

Backend::~Backend() {
    if (m_process && m_process->state() != QProcess::NotRunning) {
        m_process->kill();
        m_process->waitForFinished(1000);
    }
    if (m_updateProcess && m_updateProcess->state() != QProcess::NotRunning) {
        m_updateProcess->kill();
        m_updateProcess->waitForFinished(1000);
    }
    removeAskpass();
}

QString Backend::findRepoDirectory() {
    QStringList candidates;
    const QString fromEnvironment = qEnvironmentVariable("OMARCHY_ADDONS_DIR");
    if (!fromEnvironment.isEmpty())
        candidates << fromEnvironment;
    candidates << QDir::currentPath()
               << QDir::homePath() + "/.config/omarchy/plugins/io.github.amiradelevich.omarchy-addons"
               << QDir::homePath() + "/omarchy-addons";
    for (const QString &candidate : candidates)
        if (QFileInfo::exists(candidate + "/addons-menu.sh"))
            return candidate;
    return candidates.constFirst();
}

int Backend::installedCount() const {
    int count = 0;
    for (const Item &entry : m_items)
        count += entry.installed ? 1 : 0;
    return count;
}

const Backend::Item *Backend::item(const QString &key) const {
    for (const Item &entry : m_items)
        if (entry.key == key)
            return &entry;
    return nullptr;
}

QString Backend::menuPath() const {
    return m_repoDirectory + "/addons-menu.sh";
}

void Backend::refresh() {
    if (m_refreshProcess)
        return;
    auto *process = new QProcess(this);
    m_refreshProcess = process;
    process->setProgram("bash");
    process->setArguments({menuPath(), "--json"});
    process->setWorkingDirectory(m_repoDirectory);

    connect(process, &QProcess::finished, this, [this, process](int code, QProcess::ExitStatus status) {
        if (m_refreshProcess != process)
            return;
        m_refreshProcess = nullptr;
        const QByteArray output = process->readAllStandardOutput();
        process->deleteLater();
        if (status != QProcess::NormalExit || code != 0) {
            setStatus(tr("Cannot read the menu: %1").arg(QString::fromUtf8(process->readAllStandardError()).trimmed()));
            return;
        }
        loadMenu(output);
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError) {
        if (m_refreshProcess != process)
            return;
        m_refreshProcess = nullptr;
        process->deleteLater();
        setStatus(tr("Cannot read the menu: %1").arg(menuPath()));
    });
    process->start();
    QTimer::singleShot(15000, process, [process] {
        if (process->state() != QProcess::NotRunning)
            process->kill();
    });
}

void Backend::loadMenu(const QByteArray &json) {
    QJsonParseError error;
    const QJsonDocument document = QJsonDocument::fromJson(json, &error);
    if (error.error != QJsonParseError::NoError || !document.isObject()) {
        setStatus(tr("Cannot read the menu: %1").arg(error.errorString()));
        return;
    }
    const QJsonObject root = document.object();
    m_version = root.value("version").toString();

    QVector<Item> items;
    for (const QJsonValue &value : root.value("items").toArray()) {
        const QJsonObject object = value.toObject();
        Item entry;
        entry.key = object.value("key").toString();
        entry.section = object.value("section").toString();
        entry.label = object.value("label").toString();
        entry.action = object.value("action").toString();
        entry.installable = object.value("installable").toBool();
        entry.removable = object.value("removable").toBool();
        entry.installed = object.value("installed").toBool();
        entry.terminal = object.value("terminal").toBool();
        const QJsonObject spec = object.value("value").toObject();
        entry.valueLabel = spec.value("label").toString();
        entry.valueSecret = spec.value("secret").toBool();
        for (const QJsonValue &choice : spec.value("choices").toArray())
            entry.valueChoices.append(choice.toString());
        if (!entry.key.isEmpty())
            items.append(entry);
    }
    m_items = items;

    QSet<QString> selected;
    for (const QString &key : m_selected)
        if (const Item *entry = item(key); entry && entry->installable && !entry->terminal
                && entry->valueLabel.isEmpty())
            selected.insert(key);
    m_selected = selected;

    rebuildRows();
    emit rowsChanged();
    emit selectionChanged();
    checkUpdates(m_forceNextCheck);
    m_forceNextCheck = false;
}

void Backend::rebuildRows() {
    // Модель в QML пересоздаётся, а с ней сбрасывается прокрутка: окно
    // запоминает позицию по этому сигналу и возвращает её после.
    emit rowsAboutToChange();
    m_rows.clear();
    QString section;
    for (const Item &entry : m_items) {
        if (entry.section != section) {
            section = entry.section;
            QVariantMap header;
            header.insert("type", "header");
            header.insert("name", section);
            m_rows.append(header);
        }
        QVariantMap row;
        row.insert("type", "item");
        row.insert("key", entry.key);
        row.insert("section", entry.section);
        row.insert("label", entry.label);
        row.insert("action", entry.action);
        row.insert("installable", entry.installable);
        row.insert("removable", entry.removable);
        row.insert("installed", entry.installed);
        row.insert("terminal", entry.terminal);
        row.insert("valueLabel", entry.valueLabel);
        row.insert("valueSecret", entry.valueSecret);
        row.insert("valueChoices", entry.valueChoices);
        row.insert("actionOnly", !entry.installable);
        row.insert("update", entry.action == "update:all");
        row.insert("updateAvailable", m_updateReasons.contains(entry.key));
        row.insert("updateReason", m_updateReasons.value(entry.key));
        m_rows.append(row);
    }
}

QVariantMap Backend::selection() const {
    QVariantMap selected;
    for (const QString &key : m_selected)
        selected.insert(key, true);
    return selected;
}

void Backend::toggle(const QString &key) {
    const Item *entry = item(key);
    if (!entry || !entry->installable || entry->terminal)
        return;
    if (m_selected.contains(key))
        m_selected.remove(key);
    else
        m_selected.insert(key);
    // No model rebuild: a reset scrolls the list back to the top, and the
    // click that toggled the checkbox is often below the fold.
    emit selectionChanged();
}

void Backend::selectNone() {
    if (m_selected.isEmpty())
        return;
    m_selected.clear();
    emit selectionChanged();
}

void Backend::installSelected() {
    QSet<QString> keys;
    for (const Item &entry : m_items)
        if (entry.installable && !entry.terminal && m_selected.contains(entry.key))
            keys.insert(entry.key);
    if (keys.isEmpty()) {
        setStatus(tr("Nothing selected"));
        return;
    }
    runKeys("--install", keys);
}

void Backend::removeSelected() {
    QSet<QString> keys;
    for (const Item &entry : m_items)
        if (entry.removable && entry.installed && m_selected.contains(entry.key))
            keys.insert(entry.key);
    if (keys.isEmpty()) {
        setStatus(tr("Nothing selected"));
        return;
    }
    runKeys("--remove", keys);
}

void Backend::removeItem(const QString &key) {
    const Item *entry = item(key);
    if (!entry || !entry->removable)
        return;
    runKeys("--remove", {key});
}

void Backend::runItem(const QString &key) {
    const Item *entry = item(key);
    if (!entry)
        return;
    if (entry->terminal) {
        openInTerminal(key);
        return;
    }
    if (entry->installable && !entry->installed) {
        runKeys("--install", {key});
        return;
    }
    runMenu({"--run", key}, tr("Running…"));
}

void Backend::runItemValue(const QString &key, const QString &value) {
    const Item *entry = item(key);
    if (!entry || entry->valueLabel.isEmpty())
        return;
    runMenu({"--run", key, "--value", value}, tr("Running…"));
}

void Backend::updateAll() {
    if (m_busy)
        return;
    if (m_password.isEmpty()) {
        setStatus(tr("Enter the sudo password first"));
        return;
    }
    for (const Item &entry : m_items) {
        if (entry.action == "update:all") {
            runMenu({"--run", entry.key}, tr("Updating…"));
            return;
        }
    }
    setStatus(tr("Nothing selected"));
}

void Backend::updateItem(const QString &key) {
    const Item *entry = item(key);
    if (!entry || !entry->installable || entry->terminal)
        return;
    runKeys("--install", {key});
}

void Backend::checkUpdates(bool force) {
    if (m_updateProcess) {
        if (force)
            m_forceAfterCheck = true;
        return;
    }
    auto *process = new QProcess(this);
    m_updateProcess = process;
    m_checkingUpdates = true;
    emit checkingUpdatesChanged();

    QStringList arguments{m_repoDirectory + "/check-updates.sh", "--json"};
    if (force)
        arguments << "--refresh";
    process->setProgram("bash");
    process->setArguments(arguments);
    process->setWorkingDirectory(m_repoDirectory);

    connect(process, &QProcess::finished, this, [this, process](int code, QProcess::ExitStatus status) {
        if (m_updateProcess != process)
            return;
        m_updateProcess = nullptr;
        const QByteArray output = process->readAllStandardOutput();
        process->deleteLater();
        m_checkingUpdates = false;
        emit checkingUpdatesChanged();

        if (status == QProcess::NormalExit && code == 0) {
            const QJsonObject root = QJsonDocument::fromJson(output).object();
            QHash<QString, QString> reasons;
            for (const QJsonValue &value : root.value("items").toArray()) {
                const QJsonObject object = value.toObject();
                const QString key = object.value("key").toString();
                if (!key.isEmpty())
                    reasons.insert(key, object.value("reason").toString());
            }
            if (reasons != m_updateReasons || root.value("addon").toObject().value("available").toBool() != m_addonUpdate) {
                m_updateReasons = reasons;
                m_addonUpdate = root.value("addon").toObject().value("available").toBool();
                rebuildRows();
                emit rowsChanged();
                emit updatesChanged();
            }
        } else {
            setStatus(tr("Cannot check for updates"));
        }

        if (m_forceAfterCheck) {
            m_forceAfterCheck = false;
            checkUpdates(true);
        }
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError) {
        if (m_updateProcess != process)
            return;
        m_updateProcess = nullptr;
        process->deleteLater();
        m_checkingUpdates = false;
        emit checkingUpdatesChanged();
        if (m_forceAfterCheck) {
            m_forceAfterCheck = false;
            checkUpdates(true);
        }
    });
    process->start();
    QTimer::singleShot(120000, process, [process] {
        if (process->state() != QProcess::NotRunning)
            process->kill();
    });
}

void Backend::openInTerminal(const QString &key) {
    const QStringList command{"launch", "terminal", "bash", menuPath(), "--run", key};
    bool started = false;
    if (!QStandardPaths::findExecutable("omarchy").isEmpty())
        started = QProcess::startDetached("omarchy", command);
    if (!started)
        started = QProcess::startDetached("foot", {"-e", "bash", menuPath(), "--run", key});
    setStatus(started ? tr("Opened in a terminal") : tr("Cannot open a terminal"));
}

void Backend::runKeys(const QString &mode, const QSet<QString> &keys) {
    if (m_busy)
        return;
    if (m_password.isEmpty()) {
        setStatus(tr("Enter the sudo password first"));
        return;
    }
    QStringList arguments{mode};
    for (const Item &entry : m_items)
        if (keys.contains(entry.key))
            arguments.append(entry.key);
    if (arguments.size() == 1) {
        setStatus(tr("Nothing selected"));
        return;
    }
    runMenu(arguments, mode == "--install" ? tr("Installing…") : tr("Removing…"));
}

void Backend::runMenu(const QStringList &arguments, const QString &whileRunning) {
    if (m_busy)
        return;
    m_busy = true;
    emit busyChanged();
    m_log.clear();
    emit logChanged();
    setStatus(whileRunning);

    auto *process = new QProcess(this);
    m_process = process;
    QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
    if (!m_password.isEmpty())
        prepareAskpass(m_password, &environment);
    process->setProcessEnvironment(environment);
    process->setWorkingDirectory(m_repoDirectory);
    process->setProgram("bash");
    process->setArguments(QStringList{menuPath()} + arguments);

    connect(process, &QProcess::readyReadStandardOutput, this, [this, process] {
        appendLog(QString::fromUtf8(process->readAllStandardOutput()));
    });
    connect(process, &QProcess::readyReadStandardError, this, [this, process] {
        appendLog(QString::fromUtf8(process->readAllStandardError()));
    });
    connect(process, &QProcess::finished, this, [this, process](int code, QProcess::ExitStatus status) {
        if (m_process != process)
            return;
        appendLog(QString::fromUtf8(process->readAllStandardOutput()));
        appendLog(QString::fromUtf8(process->readAllStandardError()));
        m_process = nullptr;
        process->deleteLater();
        removeAskpass();
        m_busy = false;
        emit busyChanged();
        if (status == QProcess::NormalExit && code == 0)
            setStatus(tr("Done"));
        else
            setStatus(tr("Failed (code %1)").arg(code));
        m_forceNextCheck = true;
        refresh();
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError) {
        if (m_process != process)
            return;
        m_process = nullptr;
        process->deleteLater();
        removeAskpass();
        m_busy = false;
        emit busyChanged();
        setStatus(tr("Cannot run the menu: %1").arg(menuPath()));
    });
    process->start();
}

bool Backend::prepareAskpass(const QString &password, QProcessEnvironment *environment) {
    removeAskpass();
    m_askpassDirectory = runtimeDirectory();
    QDir directory;
    if (!directory.mkpath(m_askpassDirectory))
        return false;
    QFile::setPermissions(m_askpassDirectory,
                          QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);

    const QString passwordFile = m_askpassDirectory + "/askpass.pass";
    QFile file(passwordFile);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    QFile::setPermissions(passwordFile, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    file.write(password.toUtf8());
    file.close();

    const QString script = m_askpassDirectory + "/askpass.sh";
    QFile helper(script);
    if (!helper.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    helper.write("#!/bin/sh\nexec cat \"$OMARCHY_ADDONS_ASKPASS_FILE\"\n");
    helper.close();
    QFile::setPermissions(script, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);

    // SUDO_ASKPASS_REQUIRE=force makes even a bare `sudo` inside an installer
    // ask this helper, so the password is typed once in the window and never
    // in the terminal.
    environment->insert("OMARCHY_ADDONS_ASKPASS_FILE", passwordFile);
    environment->insert("SUDO_ASKPASS", script);
    environment->insert("SUDO_ASKPASS_REQUIRE", "force");
    return true;
}

void Backend::removeAskpass() {
    if (m_askpassDirectory.isEmpty())
        return;
    QDir(m_askpassDirectory).removeRecursively();
    m_askpassDirectory.clear();
}

void Backend::savePassword(const QString &password) {
    if (m_checkingPassword)
        return;
    QString candidate = password;
    if (candidate.endsWith('\n'))
        candidate.chop(1);
    if (candidate.isEmpty() || candidate.contains('\n')) {
        emit passwordRejected();
        return;
    }

    m_checkingPassword = true;
    // `sudo -k` clears the cached ticket, then `sudo -A -v` really asks: the
    // helper prints the password, so a wrong one is rejected instead of
    // silently reusing a ticket. (`-k -v` together never authenticate.)
    auto *reset = new QProcess(this);
    reset->setProgram(m_sudo);
    reset->setArguments({"-k"});
    connect(reset, &QProcess::finished, this, [this, reset, candidate](int, QProcess::ExitStatus) {
        reset->deleteLater();
        QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
        if (!prepareAskpass(candidate, &environment)) {
            m_checkingPassword = false;
            emit passwordRejected();
            setStatus(tr("sudo rejected the password"));
            return;
        }
        auto *check = new QProcess(this);
        check->setProcessEnvironment(environment);
        check->setProgram(m_sudo);
        check->setArguments({"-A", "-v"});
        connect(check, &QProcess::finished, this, [this, check, candidate](int code, QProcess::ExitStatus status) {
            check->deleteLater();
            removeAskpass();
            m_checkingPassword = false;
            if (status == QProcess::NormalExit && code == 0) {
                m_password = candidate;
                emit passwordSavedChanged();
                setStatus(tr("sudo password saved"));
            } else {
                emit passwordRejected();
                setStatus(tr("sudo rejected the password"));
            }
        });
        connect(check, &QProcess::errorOccurred, this, [this, check](QProcess::ProcessError) {
            check->deleteLater();
            removeAskpass();
            m_checkingPassword = false;
            emit passwordRejected();
            setStatus(tr("sudo rejected the password"));
        });
        check->start();
        QTimer::singleShot(30000, check, [check] {
            if (check->state() != QProcess::NotRunning)
                check->kill();
        });
    });
    connect(reset, &QProcess::errorOccurred, this, [this, reset](QProcess::ProcessError) {
        reset->deleteLater();
        m_checkingPassword = false;
        emit passwordRejected();
        setStatus(tr("sudo rejected the password"));
    });
    reset->start();
}

void Backend::clearPassword() {
    m_password.clear();
    removeAskpass();
    emit passwordSavedChanged();
    setStatus(QString());
}

void Backend::clearLog() {
    m_log.clear();
    emit logChanged();
}

void Backend::setStatus(const QString &status) {
    if (m_status == status)
        return;
    m_status = status;
    emit statusChanged();
}

void Backend::appendLog(const QString &text) {
    if (text.isEmpty())
        return;
    m_log += text;
    // Installers can print a lot; the window shows the tail.
    if (m_log.size() > 400000)
        m_log = m_log.right(200000);
    emit logChanged();
}
