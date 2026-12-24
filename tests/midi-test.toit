// Runs on the host: `toit run tests/midi-test.toit`

import expect show *
import io
import midi
import monitor

/** A reader that returns the $bytes_ and then blocks, like a serial port. */
class TestReader extends io.Reader:
    bytes_ /ByteArray? := ?
    constructor .bytes_:
    read_ -> ByteArray?:
        if not bytes_: (monitor.Latch).get
        result := bytes_
        bytes_ = null
        return result

/** Receives $count messages from the given $bytes. */
receive bytes/ByteArray count/int -> List:
    port := midi.Port (TestReader bytes) io.Buffer
    result := List count:
        with-timeout --ms=1_000: port.receive
    port.close
    return result

send messages/List -> ByteArray:
    out := io.Buffer
    port := midi.Port (TestReader null) out
    messages.do: port.send it
    sleep --ms=50
    port.close
    return out.bytes

main:
    test-running-status
    test-sysex
    test-queue

test-running-status:
    // The second and third note have no status byte. The last one is a NOTE-OFF.
    messages := receive #[0x91, 60, 100, 64, 101, 0xF8, 60, 0] 4
    expect-equals [midi.NOTE-ON, midi.NOTE-ON, midi.TIMING-CLOCK, midi.NOTE-OFF]
        messages.map: it.type
    expect-equals [60, 64, null, 60] (messages.map: it.item)
    expect-equals [100, 101, null, 0] (messages.map: it.value)
    expect-equals 2 messages[1].channel

    // The parameter of a system message isn't followed by a running status.
    messages = receive #[0x90, 60, 100, 0xF3, 5, 60, 0, 0x80, 61, 0] 3
    expect-equals [midi.NOTE-ON, midi.SONG-SELECT, midi.NOTE-OFF] (messages.map: it.type)
    expect-equals 61 messages[2].item

test-sysex:
    dump := #[0xF0, 0x41, 1, 2, 3, 0xF7]
    messages := receive dump 3
    expect-equals #[0x41] (messages[0] as midi.SysexMessage).vendor
    expect-equals #[1, 2, 3] (messages[1] as midi.SysexDataMessage).data
    expect-equals midi.SYSEX-END messages[2].type
    expect-equals dump (send messages)

    // A clock message in the middle of the dump is received once.
    messages = receive #[0xF0, 0x41, 1, 0xF8, 2, 0xF7, 0x90, 60, 100] 5
    expect-equals [midi.SYSEX-BEGIN, midi.TIMING-CLOCK, midi.SYSEX-DATA, midi.SYSEX-END, midi.NOTE-ON]
        messages.map: it.type
    expect-equals #[1, 2] (messages[2] as midi.SysexDataMessage).data

    messages = receive #[0xF0, 0, 0x20, 0x33, 9, 0xF7] 3
    expect-equals #[0, 0x20, 0x33] (messages[0] as midi.SysexMessage).vendor

test-queue:
    now := Time.now
    messages := List 5: | i/int |
        message := midi.Message midi.NOTE-ON --item=i --value=1
        message.channel = 1
        message.time = now
        message
    // Messages with the same time keep their order.
    expect-equals #[0x90, 0, 1, 0x90, 1, 1, 0x90, 2, 1, 0x90, 3, 1, 0x90, 4, 1] (send messages)
