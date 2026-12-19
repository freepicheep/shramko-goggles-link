"""Event channel between the macOS backend and the Swift app.

One JSON object per line on stdout. The app never parses free text: everything it reacts to
(state changes, numbers, errors) is a typed event. Human-readable lines travel as ``log`` events.

Part of Goggles Link for Mac (AGPL-3.0-or-later), built on Shramko Goggles Link.
"""
import json
import sys
import threading

import gl_journal

PROTOCOL_VERSION = 1

# States the app knows. Keep in sync with BackendState in the Swift core.
# 'reconnecting' is no longer sent: a lost connection ends the session (gl_session.stream_session).
STATES = ('starting', 'waiting_usb', 'usb_busy', 'goggles_silent', 'enabling_service', 'waiting_adb',
          'deploying', 'starting_stream', 'streaming', 'reconnecting', 'stopping', 'stopped', 'uninstalling', 'done')

# Error codes the app maps to localized help texts.
ERROR_CODES = ('second_copy', 'adb_missing', 'ffmpeg_missing', 'libusb_missing', 'not_goggles3',
               'two_goggles', 'service_mode_failed', 'adb_never_online', 'deploy_safety_stop',
               'deploy_failed', 'deploy_refused', 'encode_failed', 'window_closed', 'picture_stopped', 'goggles_lost',
               'tinkerglass', 'usb_busy', 'goggles_silent', 'bad_options', 'uninstall_failed',
               'no_driver', 'assistant_open',      # only goggles-link on Windows reports these two
               'film_refused',                    # only gl-engine
               'internal')


class Emitter:
    """Writes events as JSON lines. Thread-safe: the keep-alive and stream threads log too."""

    def __init__(self, stream=None, journal=None):
        self._stream = stream if stream is not None else sys.stdout
        self._journal = journal         # a file that gets a timestamped copy of every event, or None
        # Re-entrant: upstream's close handler logs from a signal handler, which can interrupt
        # the main thread while it holds this lock.
        self._lock = threading.RLock()
        self._listener_gone = False

    @property
    def listener_gone(self):
        return self._listener_gone

    def emit(self, event, **fields):
        """Never raises because of the listener: when the app is gone its pipe is closed, and the
        stop of the goggles (which logs every step) must still run to its end."""
        record = {'v': PROTOCOL_VERSION, 'event': event, **fields}
        line = json.dumps(record, ensure_ascii=False, separators=(',', ':'), default=str)
        with self._lock:
            self._write_journal(line)   # also after the app is gone: that is when it matters most
            if self._listener_gone:
                return
            try:
                self._stream.write(line + '\n')
                self._stream.flush()
            except (OSError, ValueError):      # broken pipe, closed file
                self._listener_gone = True

    def _write_journal(self, line):
        if self._journal is None:
            return
        try:
            self._journal.write(gl_journal.stamped(line) + '\n')
        except (OSError, ValueError):   # disk full, file closed: the session goes on without it
            self._journal = None

    def state(self, state, detail=None):
        if state not in STATES:
            raise ValueError('unknown state: %r' % (state,))
        self.emit('state', state=state, detail=detail)

    def log(self, text='', level='info'):
        for line in str(text).splitlines() or ['']:
            self.emit('log', level=level, text=line)

    def warn(self, text=''):
        self.log(text, level='warn')

    def error(self, code, text):
        if code not in ERROR_CODES:
            raise ValueError('unknown error code: %r' % (code,))
        self.emit('error', code=code, text=str(text))
