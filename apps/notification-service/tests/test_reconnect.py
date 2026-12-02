import socket
import threading
from types import SimpleNamespace
from unittest.mock import Mock

import pika

from worker import main
from worker.config import Config


def test_reconnects_after_disconnect_and_dns_failure(monkeypatch):
    config = Config("", "amqp://rabbitmq/", "", 1025, "", "", 10, 3)
    stopping = threading.Event()
    connected = threading.Event()
    waits = []

    def wait(seconds):
        assert not connected.is_set()
        waits.append(seconds)

    monkeypatch.setattr(stopping, "wait", wait)
    dropped, restored = Mock(), Mock()
    dropped.channel.return_value.consume.side_effect = pika.exceptions.StreamLostError()
    dropped.close.side_effect = ConnectionResetError()
    connect = Mock(side_effect=[dropped, socket.gaierror(), restored])
    monkeypatch.setattr(main.pika, "BlockingConnection", connect)
    restored.channel.return_value.consume.return_value = [
        (SimpleNamespace(delivery_tag=7), None, b"new event")
    ]

    def process(body, store, settings):
        assert connected.is_set() and body == b"new event"
        stopping.set()
        return True

    monkeypatch.setattr(main, "process", process)
    main.consume(config, Mock(), stopping, connected)

    assert waits == [2, 2] and connect.call_count == 3
    restored.channel.return_value.queue_bind.assert_any_call(
        "notifications.email", "flynest.events", "booking.*"
    )
    restored.channel.return_value.basic_qos.assert_called_once_with(prefetch_count=10)
    restored.channel.return_value.basic_ack.assert_called_once_with(7)
    restored.close.assert_called_once()
    assert not connected.is_set()
