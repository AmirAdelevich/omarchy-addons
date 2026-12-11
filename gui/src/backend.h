#pragma once

#include <QHash>
#include <QObject>
#include <QProcess>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

// The add-ons menu as data for the window: it asks addons-menu.sh for the list
// and its state, and runs the same script for installs and removals, so the
// numbers in the window and in the terminal are the same numbers.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList rows READ rows NOTIFY rowsChanged)
    Q_PROPERTY(int selectedCount READ selectedCount NOTIFY selectionChanged)
    Q_PROPERTY(QVariantMap selection READ selection NOTIFY selectionChanged)
    Q_PROPERTY(int installedCount READ installedCount NOTIFY rowsChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool passwordSaved READ passwordSaved NOTIFY passwordSavedChanged)
    Q_PROPERTY(int updateCount READ updateCount NOTIFY updatesChanged)
    Q_PROPERTY(bool addonUpdate READ addonUpdate NOTIFY updatesChanged)
    Q_PROPERTY(bool checkingUpdates READ checkingUpdates NOTIFY checkingUpdatesChanged)
    Q_PROPERTY(QString log READ log NOTIFY logChanged)
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    Q_PROPERTY(QString version READ version NOTIFY rowsChanged)
    Q_PROPERTY(QString repoDirectory READ repoDirectory CONSTANT)

public:
    // Tests pass their own directory with a fake addons-menu.sh and sudo.
    explicit Backend(const QString &repoDirectory = {}, const QString &sudoProgram = {}, QObject *parent = nullptr);
    ~Backend() override;

    QVariantList rows() const { return m_rows; }
    int selectedCount() const { return m_selected.size(); }
    QVariantMap selection() const;
    int installedCount() const;
    bool busy() const { return m_busy; }
    bool passwordSaved() const { return !m_password.isEmpty(); }
    int updateCount() const { return m_updateReasons.size() + (m_addonUpdate ? 1 : 0); }
    bool addonUpdate() const { return m_addonUpdate; }
    bool checkingUpdates() const { return m_checkingUpdates; }
    QString log() const { return m_log; }
    QString status() const { return m_status; }
    QString version() const { return m_version; }
    QString repoDirectory() const { return m_repoDirectory; }

    static QString findRepoDirectory();

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void toggle(const QString &key);
    Q_INVOKABLE void selectNone();
    Q_INVOKABLE void installSelected();
    Q_INVOKABLE void removeSelected();
    Q_INVOKABLE void removeItem(const QString &key);
    Q_INVOKABLE void runItem(const QString &key);
    Q_INVOKABLE void runItemValue(const QString &key, const QString &value);
    Q_INVOKABLE void updateAll();
    Q_INVOKABLE void updateItem(const QString &key);
    Q_INVOKABLE void checkUpdates(bool force = false);
    Q_INVOKABLE void openInTerminal(const QString &key);
    Q_INVOKABLE void savePassword(const QString &password);
    Q_INVOKABLE void clearPassword();
    Q_INVOKABLE void clearLog();

signals:
    // Приходит до пересборки модели: строка «rows» сбрасывает ListView,
    // и позицию списка надо запомнить ещё до этого момента.
    void rowsAboutToChange();
    void rowsChanged();
    void selectionChanged();
    void busyChanged();
    void passwordSavedChanged();
    void passwordRejected();
    void logChanged();
    void statusChanged();
    void updatesChanged();
    void checkingUpdatesChanged();

private:
    struct Item {
        QString key;
        QString section;
        QString label;
        QString action;
        bool installable = false;
        bool removable = false;
        bool installed = false;
        bool terminal = false;
        QString valueLabel;     // графическое окно спрашивает ответ вместо терминала
        bool valueSecret = false;
        QStringList valueChoices;
    };

    const Item *item(const QString &key) const;
    void loadMenu(const QByteArray &json);
    void rebuildRows();
    void setStatus(const QString &status);
    void appendLog(const QString &text);
    void runMenu(const QStringList &arguments, const QString &whileRunning);
    void runKeys(const QString &mode, const QSet<QString> &keys);
    QString menuPath() const;
    bool prepareAskpass(const QString &password, QProcessEnvironment *environment);
    void removeAskpass();

    QString m_repoDirectory;
    QString m_sudo;
    QVector<Item> m_items;
    QVariantList m_rows;
    QSet<QString> m_selected;
    QString m_version;
    bool m_busy = false;
    bool m_checkingPassword = false;
    QString m_log;
    QString m_status;
    QString m_password;
    QString m_askpassDirectory;
    QProcess *m_process = nullptr;
    QProcess *m_refreshProcess = nullptr;
    QProcess *m_updateProcess = nullptr;
    QHash<QString, QString> m_updateReasons;
    bool m_addonUpdate = false;
    bool m_checkingUpdates = false;
    bool m_forceAfterCheck = false;
    bool m_forceNextCheck = false;
};
