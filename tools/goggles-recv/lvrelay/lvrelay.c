// SPDX-License-Identifier: AGPL-3.0-or-later
//
// lvrelay — the goggles-side half of the "Goggles to PC" tab in this program's service mode (adb).
// Part of Shramko Goggles Link (AGPL-3.0-or-later). Runs ON a DJI Goggles 3 as /data/local/tmp/ggl_lvrelay,
// started by the PC (gui/recv/source.py AdbLiveSource) as `adb exec-out "/data/local/tmp/ggl_lvrelay - 0 2>/dev/null"`.
//
// What it does: it is a LiveView client of the goggles' own UDP service on 127.0.0.1:9003 and writes every datagram
// of its session, unchanged, to stdout. The PC splits the pipe back into datagrams (the first 15 bits of each,
// little-endian, are its length) and reassembles the video with gui/recv/live_protocol.py. It sends the service the
// same 48-byte stream request (once a second until video comes) and the same 30-byte acknowledgement of a unit's
// last part as goggle-3-liveview's LiveProtocol.cs (knpuma, MIT; notice in ../goggle-3-liveview-LICENSE.txt), the
// bytes gui/recv/live_protocol.py already ports. Nothing else: no file is written, no property set, no process
// signalled; the only socket is one UDP socket connected to 127.0.0.1:9003.
//
// Measured 18.12.2026 on a DJI Goggles 3, firmware 01.00.16.00:
//   - UDP 9003 is owned by dji_sw_uav and bound to 0.0.0.0, on stock goggles and in service mode alike. The stream
//     request sent from the goggles themselves to 127.0.0.1:9003 gets the same answers as over the OTG USB network,
//     so in service mode the PC needs no network, no administrator permission and no reboot.
//   - "Share Liveview to Mobile Device via Wi-Fi" tile OFF: the session is confirmed (type 0) and about 10 status
//     datagrams a second come (type 1), no video. Tile ON: about 570 video datagrams a second, about 7 Mbit/s,
//     1920x1080 High. The goggles switch the tile off at every power-on.
//   - The picture is the goggles' own screen (menus, tile bar, OSD, Album grid); no aircraft is needed. During
//     full-screen Album playback DJI stops the share (0 video datagrams); back on the grid it resumes.
//   - The acknowledgement paces DJI's sender: an ack that comes late makes it drop whole frames (never part of a
//     unit, so the PC sees no broken unit, only gaps in frame_num). Same home screen, 10 s, frame_num of every slice
//     (ffmpeg trace_headers; the SPS has gaps_in_frame_num_allowed_flag 0, so a gap is a frame DJI encoded and never
//     sent): a relay that wrote each datagram unbuffered to the adb pipe and acked a unit only after that write
//     returned gave 260 slices with 29 gaps (inside the program about 35 units/s instead of 50; a Record file had 61
//     gaps in 393 slices); the same request and ack bytes with buffered output gave 289 slices, 0 gaps, 55 units/s.
//     So the last part of a unit is acknowledged BEFORE it is written, and stdout goes through a 256 KiB buffer that
//     is written out when a unit is complete, when a datagram other than video comes, when nothing came for 250 ms,
//     when it is full, and before the end.
//
// usage: ggl_lvrelay - SECONDS
//   "-" = stdout (the only output there is); SECONDS 0 = no time limit. It ends when stdout closes (SIGPIPE, EPIPE,
//   or the reader hung up while nothing arrived), or after SECONDS. Counts go to stderr only.
//
// Build: build.sh beside this file (Android NDK r26d, aarch64-linux-android24-clang -O2 -s -fno-ident, dynamic).
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#define LIVEVIEW_PORT 9003
#define STATS_EVERY_S 5.0

static double now_s(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}

// The header checksum: the XOR of the first seven bytes (gui/recv/live_protocol.py header_xor).
static uint8_t header_xor(const uint8_t *b) {
    uint8_t r = 0;
    for (int i = 0; i < 7; i++) r ^= b[i];
    return r;
}

// 1..0xFFFE, never 0 or 0xFFFF (the same range as gui/recv/live_protocol.py).
static uint16_t new_session(void) {
    uint16_t s = 0;
    int fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
    if (fd >= 0) {
        if (read(fd, &s, sizeof s) != (ssize_t)sizeof s) s = 0;
        close(fd);
    }
    if (s == 0) s = (uint16_t)((unsigned)time(NULL) ^ (unsigned)getpid());
    return (uint16_t)(1 + s % 0xfffe);
}

// All of buf to stdout; -1 when the reader is gone (EPIPE) or stdout fails otherwise.
static int write_all(const uint8_t *buf, size_t len) {
    while (len > 0) {
        ssize_t w = write(STDOUT_FILENO, buf, len);
        if (w < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        buf += w;
        len -= (size_t)w;
    }
    return 0;
}

// stdout through a buffer: one write per unit instead of one per datagram, and the adb pipe blocking for a moment
// no longer holds back the acknowledgement (see the measurement above). A datagram is at most 0x7fff bytes.
static uint8_t out_buf[256 << 10];
static size_t out_len = 0;

// What is buffered to stdout now; -1 as write_all (the reader is gone).
static int stdout_flush(void) {
    if (out_len == 0) return 0;
    int r = write_all(out_buf, out_len);
    out_len = 0;
    return r;
}

// One datagram into the buffer (written out first when it would not fit); -1 as write_all.
static int stdout_put(const uint8_t *b, size_t len) {
    if (out_len + len > sizeof out_buf && stdout_flush() < 0) return -1;
    memcpy(out_buf + out_len, b, len);
    out_len += len;
    return 0;
}

// True when the reader of stdout has gone (a pipe reports POLLERR, a socket POLLHUP). Checked on every turn, so the
// relay also ends when nothing arrives to write (the service silent, the tile off and no status either).
static int stdout_gone(void) {
    struct pollfd p = {STDOUT_FILENO, 0, 0};
    return poll(&p, 1, 0) > 0 && (p.revents & (POLLERR | POLLHUP | POLLNVAL)) != 0;
}

static void usage(void) {
    fprintf(stderr, "usage: ggl_lvrelay - SECONDS   (stdout only; SECONDS 0 = until stdout closes)\n");
}

int main(int argc, char **argv) {
    if (argc != 3 || strcmp(argv[1], "-") != 0) {
        usage();
        return 2;
    }
    char *end = NULL;
    double seconds = strtod(argv[2], &end);
    if (end == argv[2] || *end != '\0' || seconds < 0) {
        usage();
        return 2;
    }
    signal(SIGPIPE, SIG_DFL);   // a closed reader ends the relay even if the parent ignored SIGPIPE

    uint16_t session = new_session();
    // goggle-3-liveview LiveProtocol.cs CreateHandshake: bytes 2..3 the session, byte 7 the checksum.
    uint8_t hs[48] = {0x30, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xd0, 0xe9, 0x64, 0x00, 0x64, 0x00, 0xc0, 0x05,
                      0x14, 0x00, 0x00, 0x0a, 0x00, 0x64, 0x00, 0x64, 0x00, 0xc0, 0x05, 0x14, 0x00, 0x00, 0x64, 0x00,
                      0x14, 0x00, 0x64, 0x00, 0xc0, 0x05, 0x14, 0x00, 0x00, 0x64, 0x00, 0x01, 0x01, 0x04, 0x0a, 0x02};
    hs[2] = (uint8_t)(session & 0xff);
    hs[3] = (uint8_t)(session >> 8);
    hs[7] = header_xor(hs);

    int s = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (s < 0) {
        perror("ggl_lvrelay: socket");
        return 1;
    }
    int rcv = 4 << 20;
    setsockopt(s, SOL_SOCKET, SO_RCVBUF, &rcv, sizeof rcv);
    struct timeval tv = {0, 250000};
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    struct sockaddr_in to;
    memset(&to, 0, sizeof to);
    to.sin_family = AF_INET;
    to.sin_port = htons(LIVEVIEW_PORT);
    to.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (connect(s, (struct sockaddr *)&to, sizeof to) < 0) {
        perror("ggl_lvrelay: connect");
        return 1;
    }

    double start = now_s(), last_request = -10.0, stats_at = start;
    long count[8] = {0}, bytes = 0, video_since = 0;
    int streaming = 0;
    static uint8_t buf[65536];
    while (seconds == 0 || now_s() - start < seconds) {
        if (stdout_gone()) break;
        double now = now_s();
        if (now - stats_at >= STATS_EVERY_S) {
            fprintf(stderr, "t=%.0f video datagrams/s=%.0f\n", now - start, video_since / (now - stats_at));
            video_since = 0;
            stats_at = now;
        }
        if (!streaming && now - last_request >= 1.0) {
            send(s, hs, sizeof hs, 0);
            last_request = now;
        }
        ssize_t len = recv(s, buf, sizeof buf, 0);
        if (len <= 0) {
            if (stdout_flush() < 0) break;   // nothing came for 250 ms: what is buffered goes out now
            continue;
        }
        // The PC finds each datagram by the length in its first 15 bits: only whole datagrams of this session.
        if (len < 8 || ((buf[0] | buf[1] << 8) & 0x7fff) != len || (buf[2] | buf[3] << 8) != session) continue;
        count[buf[6] & 7]++;
        bytes += len;
        int video = buf[6] == 2 && len >= 20, last = 0;
        if (video) {
            streaming = 1;
            video_since++;
            int parts = buf[17] & 0x7f;
            int part = (buf[17] >> 7) | (buf[18] << 1) | (buf[19] << 9);
            last = parts != 0 && part + 1 == parts;
        }
        if (last) {
            // goggle-3-liveview LiveProtocol.cs CreateAck: the last part of a unit is acknowledged by its sequence,
            // at once, before the datagram goes to stdout (a late ack makes DJI drop whole frames).
            uint16_t seq = (uint16_t)(buf[4] | buf[5] << 8);
            uint8_t ack[30] = {0x1e, 0x80, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                               0xd0, 0xe9, 0xd0, 0xe9, 0x00, 0x00, 0xd0, 0xe9, 0xd8, 0xe9, 0x00, 0x00, 0x00, 0x00, 0x00,
                               0x00};
            ack[2] = (uint8_t)(session & 0xff);
            ack[3] = (uint8_t)(session >> 8);
            ack[8] = ack[10] = (uint8_t)(seq & 0xff);
            ack[9] = ack[11] = (uint8_t)(seq >> 8);
            ack[7] = header_xor(ack);
            send(s, ack, sizeof ack, 0);
        }
        if (stdout_put(buf, (size_t)len) < 0) break;
        // A complete unit, or a status/confirmation datagram (about 10 a second): out to the PC now.
        if ((last || !video) && stdout_flush() < 0) break;
    }
    stdout_flush();
    close(s);
    fprintf(stderr, "ggl_lvrelay session %u: type0 %ld type1 %ld type2 %ld other %ld, %ld bytes\n", session, count[0],
            count[1], count[2], count[3] + count[4] + count[5] + count[6] + count[7], bytes);
    return 0;
}
