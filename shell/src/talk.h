#pragma once
#include <QAbstractListModel>
#include <QPointer>
#include <QProcess>
#include <QTimer>
#include <QVariant>
#include <QVideoSink>
#include <QVideoFrame>
#include <memory>

class CastManager;
class CastStream;
class Session;
class QScreen;
namespace KWayland::Client {
class FakeInput;
}

// The conversation, oldest first. Each row is one bubble, as bmc-talk describes it.
class TalkList : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
    using QAbstractListModel::QAbstractListModel;
    enum { Item = Qt::UserRole, Before };                       // Before: the bubble above, for days and grouping
    int count() const { return int(m_all.size()); }
    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : count(); }
    QVariant data(const QModelIndex &i, int role) const override;
    QHash<int, QByteArray> roleNames() const override { return {{Item, "item"}, {Before, "before"}}; }
    void fill(const QVariantList &items);
    void put(const QVariantMap &item);
    Q_INVOKABLE QVariantMap find(const QString &id) const;
    Q_INVOKABLE int place(const QString &id) const;
    Q_INVOKABLE QVariantMap at(int row) const { return m_all.value(row); }
    Q_INVOKABLE QVariantList shared() const;                    // every file, newest first: [{item, about, n}]
    Q_INVOKABLE QList<int> search(const QString &words) const;  // rows that have all of them, newest first

Q_SIGNALS:
    void countChanged();

private:
    QList<QVariantMap> m_all;
};

// Messages, calls, screen sharing and helping between the two founders' laptops. The work is done by bmc-talk,
// a program of its own; this starts it, keeps what it says, and does what only the desktop can: taking the
// picture of the screen, and moving the pointer for a helper.
class Talk : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    Q_PROPERTY(QVariantMap other MEMBER m_friend NOTIFY friendChanged)     // name, on, direct; empty when no laptop is linked
    Q_PROPERTY(QVariantMap call MEMBER m_call NOTIFY callChanged)          // empty when there is none
    Q_PROPERTY(QString code MEMBER m_code NOTIFY linkChanged)
    Q_PROPERTY(double until MEMBER m_until NOTIFY linkChanged)
    Q_PROPERTY(bool linking MEMBER m_linking NOTIFY linkChanged)
    Q_PROPERTY(QString linkProblem MEMBER m_linkProblem NOTIFY linkChanged)
    Q_PROPERTY(TalkList *messages READ messages CONSTANT)
    Q_PROPERTY(QVariantMap files MEMBER m_files NOTIFY filesChanged)       // "message/number" -> state, path, got, why
    Q_PROPERTY(int unread MEMBER m_unread NOTIFY marksChanged)
    Q_PROPERTY(int have MEMBER m_have NOTIFY marksChanged)                 // how far they have and have read my messages
    Q_PROPERTY(int read MEMBER m_read NOTIFY marksChanged)
    Q_PROPERTY(bool typing MEMBER m_typing NOTIFY typingChanged)
    Q_PROPERTY(QVariantMap devices MEMBER m_devices NOTIFY devicesChanged)
    Q_PROPERTY(double myLevel MEMBER m_mine NOTIFY levelChanged)
    Q_PROPERTY(double theirLevel MEMBER m_theirs NOTIFY levelChanged)
    Q_PROPERTY(QString sharing MEMBER m_sharing NOTIFY callChanged)        // what I share: a screen's or window's name
    Q_PROPERTY(bool looking MEMBER m_looking NOTIFY lookingChanged)        // the messages are in front of the founder
public:
    explicit Talk(Session *session, QObject *parent = nullptr);
    ~Talk() override;
    bool running() const { return m_work.state() == QProcess::Running; }
    TalkList *messages() { return &m_list; }

    Q_INVOKABLE void tell(const QString &what, const QVariantMap &more = {});
    Q_INVOKABLE void sendFiles(const QStringList &paths, const QString &text = {}, const QString &reply = {});
    Q_INVOKABLE void showScreen(int screen, bool sound);
    Q_INVOKABLE void showWindow(const QString &id, const QString &name, int width, int height, bool sound);
    Q_INVOKABLE void stopShowing();
    Q_INVOKABLE void letIn();                                              // yes to a helper: my whole screen, then my pointer
    Q_INVOKABLE void offer();                                              // the same, before they asked
    Q_INVOKABLE void showCall() { Q_EMIT callWanted(); }
    Q_INVOKABLE static void copy(const QString &text);
    Q_INVOKABLE QStringList pasted() const;                                // files or a picture on the clipboard, as files
    Q_INVOKABLE static QVariantList screens();                             // [{name, width, height}]

    void connectInput();                                                   // after the app has its Wayland connection
    void take(const QByteArray &line);                                     // one line from bmc-talk; public for tests
    Q_INVOKABLE static int keyOf(quint32 scan) { return scan > 8 ? int(scan) - 8 : 0; } // what the window manager calls a key -> what the laptop calls it
    static QStringList words(const QString &dir, const QString &run, const QString &downloads, const QString &name);

private Q_SLOTS:
    void locked(bool on);

Q_SIGNALS:
    void runningChanged();
    void friendChanged();
    void callChanged();
    void linkChanged();
    void filesChanged();
    void marksChanged();
    void typingChanged();
    void devicesChanged();
    void levelChanged();
    void said(const QVariantMap &item);                                    // a new bubble from the other side
    void wrote();                                                          // a new one of mine
    void fetched(const QString &path);                                     // a file is in Downloads
    void oops(const QString &why);
    void linked(const QString &name);
    void removed(const QString &name);
    void over(const QString &why, bool mine, bool talked);
    void helpOver(bool refused);
    void frame(const QString &name);
    void lookingChanged();
    void callWanted();

private:
    void follow();                                                         // runs while a founder is signed in
    void show(CastStream *cast, const QString &name, int width, int height, bool whole, bool sound);
    void press(const QVariantMap &input);
    void letGo();
    void quiet();
    Session *m_session;
    QProcess m_work;
    QString m_who;
    QByteArray m_rest;
    TalkList m_list;
    QVariantMap m_friend, m_call, m_files, m_devices;
    QString m_code, m_linkProblem, m_sharing;
    double m_until = 0, m_mine = 0, m_theirs = 0;
    bool m_linking = false, m_typing = false, m_yes = false, m_offer = false, m_looking = false;
    int m_unread = 0, m_have = 0, m_read = 0, m_falls = 0;
    QTimer m_again, m_still;
    std::unique_ptr<CastManager> m_casts;
    std::unique_ptr<CastStream> m_cast;
    QPointer<QScreen> m_screen;                                            // the one a helper sees
    QPointer<KWayland::Client::FakeInput> m_hand;
    QList<int> m_keys, m_buttons;                                          // held down for the helper right now
};

// Puts one of a call's moving pictures on screen. `source`: "them", "screen" or "me".
class TalkView : public QObject {
    Q_OBJECT
    Q_PROPERTY(Talk *talk MEMBER m_talk WRITE setTalk NOTIFY changed)
    Q_PROPERTY(QString source MEMBER m_source NOTIFY changed)
    Q_PROPERTY(QVideoSink *to MEMBER m_to NOTIFY changed)
    Q_PROPERTY(QSize size READ size NOTIFY sized)                          // empty until the first picture
public:
    using QObject::QObject;
    ~TalkView() override;
    void setTalk(Talk *talk);
    QSize size() const { return m_size; }
    // The newest picture in memory laid out by bmc-talk (talk/src/frames.rs), or an invalid one.
    static QVideoFrame newest(const uchar *map, qint64 size);
    static QString folder();

Q_SIGNALS:
    void changed();
    void sized();

private:
    void draw();
    void close();
    QPointer<Talk> m_talk;
    QString m_source;
    QPointer<QVideoSink> m_to;
    QSize m_size;
    const uchar *m_map = nullptr;
    qint64 m_long = 0;
    quint64 m_file = 0;                                                    // which file it is, because each call makes new ones
};
