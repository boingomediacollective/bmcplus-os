// Installs, updates and removes Flatpak apps for the person who is signed in. It never needs administrator rights.
// It is a program of its own so that a problem in here can't take the desktop with it.
//
//   bmc-apps list                         every installed app
//   bmc-apps size ID                      what an install would take, without doing it
//   bmc-apps install ID ROOM              stops before downloading if it needs more than ROOM bytes
//   bmc-apps remove ID                    and whatever only that app needed
//   bmc-apps update ROOM                  every installed app
//
// It answers with one JSON object on each line: {"event": "app" | "sizes" | "progress" | "done" | "failed", ...}.
// "why" in a failure is one of: room, offline, missing, stopped, other.
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QString>
#include <cstdio>
#include <flatpak.h>
#include <glib-unix.h>
#include <memory>

using namespace Qt::StringLiterals;

namespace {
template <typename T> struct Unref { void operator()(T *p) const { g_object_unref(p); } };
template <typename T> using Held = std::unique_ptr<T, Unref<T>>;
struct FreeArray { void operator()(GPtrArray *p) const { g_ptr_array_unref(p); } };
using Array = std::unique_ptr<GPtrArray, FreeArray>;

void say(const QJsonObject &o)
{
    const QByteArray line = QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n';
    fwrite(line.constData(), 1, line.size(), stdout);
    fflush(stdout);
}

struct Job {
    guint64 room = G_MAXUINT64, down = 0, disk = 0, finished = 0;
    bool look = false, tooBig = false, quietly = false;
    int last = -1;
};

// Without internet, Flatpak only says that it can't find the app.
bool storeAnswers(FlatpakInstallation *in)
{
    Held<FlatpakRemote> hub(flatpak_installation_get_remote_by_name(in, "flathub", nullptr, nullptr));
    g_autofree char *url = hub ? flatpak_remote_get_url(hub.get()) : nullptr;
    if (!url)
        return true;
    Held<GSocketClient> client(g_socket_client_new());
    g_socket_client_set_timeout(client.get(), 6);
    Held<GSocketConnection> link(g_socket_client_connect_to_uri(client.get(), url, 443, nullptr, nullptr));
    return bool(link);
}

int failed(const GError *e, const Job &job = {}, FlatpakInstallation *in = nullptr)
{
    QString why = u"other"_s;
    if (job.tooBig || g_error_matches(e, FLATPAK_ERROR, FLATPAK_ERROR_OUT_OF_SPACE) || g_error_matches(e, G_IO_ERROR, G_IO_ERROR_NO_SPACE))
        why = u"room"_s;
    else if (g_error_matches(e, G_IO_ERROR, G_IO_ERROR_CANCELLED))
        why = u"stopped"_s;
    else if (g_error_matches(e, FLATPAK_ERROR, FLATPAK_ERROR_REF_NOT_FOUND))
        why = in && !storeAnswers(in) ? u"offline"_s : u"missing"_s;
    else if (g_error_matches(e, G_IO_ERROR, G_IO_ERROR_HOST_NOT_FOUND) || g_error_matches(e, G_IO_ERROR, G_IO_ERROR_TIMED_OUT)
             || g_error_matches(e, G_IO_ERROR, G_IO_ERROR_NETWORK_UNREACHABLE) || g_error_matches(e, G_IO_ERROR, G_IO_ERROR_CONNECTION_REFUSED)
             || (e && e->domain == G_RESOLVER_ERROR) || (e && QString::fromUtf8(e->message).contains("resolv"_L1, Qt::CaseInsensitive)))
        why = u"offline"_s;
    say({{u"event"_s, u"failed"_s}, {u"why"_s, why}, {u"text"_s, e ? QString::fromUtf8(e->message) : QString()}});
    return 1;
}

// Everything the job will do is known here, and nothing has been downloaded yet.
gboolean onReady(FlatpakTransaction *t, gpointer data)
{
    Job &job = *static_cast<Job *>(data);
    guint64 largest = 0;
    GList *ops = flatpak_transaction_get_operations(t);
    for (GList *l = ops; l; l = l->next) {
        auto *op = static_cast<FlatpakTransactionOperation *>(l->data);
        const auto kind = flatpak_transaction_operation_get_operation_type(op);
        if (kind == FLATPAK_TRANSACTION_OPERATION_UNINSTALL)
            continue;
        const guint64 down = flatpak_transaction_operation_get_download_size(op), disk = flatpak_transaction_operation_get_installed_size(op);
        job.down += down;
        // An update shares most files with the version before it. Counting it in full keeps this on the safe side.
        job.disk += disk;
        largest = qMax(largest, down);
    }
    g_list_free_full(ops, g_object_unref);
    // The largest piece is on the disk twice for a moment: as it was downloaded, and unpacked.
    const guint64 need = job.disk + largest;
    if (!job.quietly)
        say({{u"event"_s, u"sizes"_s}, {u"download"_s, double(job.down)}, {u"installed"_s, double(job.disk)}, {u"need"_s, double(need)}});
    if (job.look)
        return FALSE;
    job.tooBig = need > job.room;
    return !job.tooBig;
}

struct Step {
    Job *job;
    guint64 size;
};

void onProgress(FlatpakTransactionProgress *p, gpointer data)
{
    const Step &s = *static_cast<Step *>(data);
    const double part = flatpak_transaction_progress_get_progress(p) / 100.;
    const double all = s.job->down ? (double(s.job->finished) + part * double(s.size)) / double(s.job->down) : part;
    const int percent = qBound(0, int(all * 100), 100);
    if (percent != s.job->last)
        say({{u"event"_s, u"progress"_s}, {u"part"_s, percent / 100.}});
    s.job->last = percent;
}

void onStart(FlatpakTransaction *, FlatpakTransactionOperation *op, FlatpakTransactionProgress *p, gpointer data)
{
    auto *step = new Step{static_cast<Job *>(data), flatpak_transaction_operation_get_download_size(op)};
    flatpak_transaction_progress_set_update_frequency(p, 300);
    g_signal_connect_data(p, "changed", G_CALLBACK(onProgress), step, [](gpointer d, GClosure *) { delete static_cast<Step *>(d); }, GConnectFlags(0));
}

void onFinished(FlatpakTransaction *, FlatpakTransactionOperation *op, const char *, FlatpakTransactionResult, gpointer data)
{
    static_cast<Job *>(data)->finished += flatpak_transaction_operation_get_download_size(op);
}

gboolean onProblem(FlatpakTransaction *, FlatpakTransactionOperation *, const GError *, FlatpakTransactionErrorDetails details, gpointer)
{
    return details & FLATPAK_TRANSACTION_ERROR_DETAILS_NON_FATAL;
}

Held<GCancellable> gStop;

// Flatpak's own calls block, so signals are caught on a thread of their own.
void catchStop()
{
    gStop.reset(g_cancellable_new());
    sigset_t set;
    sigemptyset(&set);
    sigaddset(&set, SIGTERM);
    sigaddset(&set, SIGINT);
    pthread_sigmask(SIG_BLOCK, &set, nullptr);
    g_thread_unref(g_thread_new("stop", [](gpointer) -> gpointer {
        sigset_t s;
        sigemptyset(&s);
        sigaddset(&s, SIGTERM);
        sigaddset(&s, SIGINT);
        int got;
        sigwait(&s, &got);
        g_cancellable_cancel(gStop.get());
        return nullptr;
    }, nullptr));
}

Held<FlatpakTransaction> transaction(FlatpakInstallation *in, Job &job, GError **e)
{
    Held<FlatpakTransaction> t(flatpak_transaction_new_for_installation(in, gStop.get(), e));
    if (!t)
        return t;
    flatpak_transaction_set_no_interaction(t.get(), TRUE);
    g_signal_connect(t.get(), "ready-pre-auth", G_CALLBACK(onReady), &job);
    g_signal_connect(t.get(), "new-operation", G_CALLBACK(onStart), &job);
    g_signal_connect(t.get(), "operation-done", G_CALLBACK(onFinished), &job);
    g_signal_connect(t.get(), "operation-error", G_CALLBACK(onProblem), &job);
    return t;
}

QString idOf(FlatpakInstalledRef *r) { return QString::fromUtf8(flatpak_ref_get_name(FLATPAK_REF(r))); }

// What the last app needed and nothing else does. Not being able to tidy up is no reason to report a failure.
void tidy(FlatpakInstallation *in)
{
    const Array left(flatpak_installation_list_unused_refs(in, nullptr, gStop.get(), nullptr));
    if (!left || !left->len)
        return;
    Job job;
    job.quietly = true;
    const auto t = transaction(in, job, nullptr);
    if (!t)
        return;
    for (guint i = 0; i < left->len; ++i) {
        g_autofree char *name = flatpak_ref_format_ref(FLATPAK_REF(left->pdata[i]));
        flatpak_transaction_add_uninstall(t.get(), name, nullptr);
    }
    flatpak_transaction_run(t.get(), gStop.get(), nullptr);
}
}

int main(int argc, char **argv)
{
    const QString what = argc > 1 ? QString::fromUtf8(argv[1]) : QString(), id = argc > 2 ? QString::fromUtf8(argv[2]) : QString();
    static const QRegularExpression name(u"^[A-Za-z_][A-Za-z0-9_-]*(\\.[A-Za-z0-9_-]+){2,}\\z"_s);
    const bool one = what == "size"_L1 || what == "install"_L1 || what == "remove"_L1;
    if ((one && (!name.match(id).hasMatch() || id.size() > 255)) || !(one || what == "list"_L1 || what == "update"_L1)) {
        say({{u"event"_s, u"failed"_s}, {u"why"_s, u"other"_s}, {u"text"_s, u"Not a name of an app."_s}});
        return 2;
    }
    catchStop();
    GError *e = nullptr;
    Held<FlatpakInstallation> in(flatpak_installation_new_user(gStop.get(), &e));
    if (!in)
        return failed(e);

    if (what == "list"_L1) {
        const Array apps(flatpak_installation_list_installed_refs_by_kind(in.get(), FLATPAK_REF_KIND_APP, gStop.get(), &e));
        if (!apps)
            return failed(e);
        for (guint i = 0; i < apps->len; ++i) {
            auto *r = FLATPAK_INSTALLED_REF(apps->pdata[i]);
            say({{u"event"_s, u"app"_s}, {u"id"_s, idOf(r)}, {u"size"_s, double(flatpak_installed_ref_get_installed_size(r))},
                 {u"version"_s, QString::fromUtf8(flatpak_installed_ref_get_appdata_version(r))}});
        }
        say({{u"event"_s, u"done"_s}});
        return 0;
    }

    Job job;
    if (what == "size"_L1 || what == "install"_L1) {
        // Flathub's address and signing key come with bmcOS, so nothing on the way can swap them.
        g_autofree char *text = nullptr;
        gsize length = 0;
        const QByteArray file = qEnvironmentVariable("BMC_FLATPAK_REPO", u"/usr/share/bmcplus/flathub.flatpakrepo"_s).toUtf8();
        if (!g_file_get_contents(file.constData(), &text, &length, &e))
            return failed(e);
        g_autoptr(GBytes) bytes = g_bytes_new(text, length);
        Held<FlatpakRemote> hub(flatpak_remote_new_from_file("flathub", bytes, &e));
        if (!hub || !flatpak_installation_add_remote(in.get(), hub.get(), TRUE, gStop.get(), &e))
            return failed(e);
        // English only: every other language would take room.
        flatpak_installation_set_config_sync(in.get(), "languages", "en", gStop.get(), nullptr);
    }
    job.look = what == "size"_L1;
    if (what == "install"_L1 && argc > 3)
        job.room = QString::fromUtf8(argv[3]).toULongLong();
    if (what == "update"_L1 && argc > 2)
        job.room = id.toULongLong();

    const auto t = transaction(in.get(), job, &e);
    if (!t)
        return failed(e);
    bool any = true;
    if (what == "size"_L1 || what == "install"_L1) {
        const QByteArray ref = "app/" + id.toUtf8() + "/" + flatpak_get_default_arch() + "/stable";
        if (!flatpak_transaction_add_install(t.get(), "flathub", ref.constData(), nullptr, &e)) {
            if (!g_error_matches(e, FLATPAK_ERROR, FLATPAK_ERROR_ALREADY_INSTALLED))
                return failed(e, job, in.get());
            g_clear_error(&e);
            any = false;
        }
    } else if (what == "remove"_L1) {
        const Array apps(flatpak_installation_list_installed_refs_by_kind(in.get(), FLATPAK_REF_KIND_APP, gStop.get(), &e));
        if (!apps)
            return failed(e);
        any = false;
        for (guint i = 0; i < apps->len; ++i)
            if (auto *r = FLATPAK_INSTALLED_REF(apps->pdata[i]); idOf(r) == id) {
                g_autofree char *ref = flatpak_ref_format_ref(FLATPAK_REF(r));
                if (!flatpak_transaction_add_uninstall(t.get(), ref, &e))
                    return failed(e);
                any = true;
            }
    } else {
        const Array old(flatpak_installation_list_installed_refs_for_update(in.get(), gStop.get(), &e));
        if (!old)
            return failed(e);
        any = old->len > 0;
        for (guint i = 0; i < old->len; ++i) {
            g_autofree char *ref = flatpak_ref_format_ref(FLATPAK_REF(old->pdata[i]));
            if (!flatpak_transaction_add_update(t.get(), ref, nullptr, nullptr, &e))
                return failed(e);
        }
    }
    if (any && !flatpak_transaction_run(t.get(), gStop.get(), &e)) {
        if (job.look && g_error_matches(e, FLATPAK_ERROR, FLATPAK_ERROR_ABORTED))
            return 0;
        return failed(e, job, in.get());
    }
    if (what == "remove"_L1)
        tidy(in.get());
    say({{u"event"_s, u"done"_s}, {u"changed"_s, any}});
    return 0;
}
