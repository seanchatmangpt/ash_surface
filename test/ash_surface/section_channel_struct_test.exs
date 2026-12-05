defmodule AshSurface.Section.ChannelStructTest do
  # async: false -- other suites compile/purge modules; this pins that the Channel
  # struct modules stay loadable and constructible after a full-suite run.
  use ExUnit.Case, async: false

  alias AshSurface.Compiler.Section.Channel

  test "Channel and Channel.Event structs are defined and constructible" do
    assert {:module, Channel} = Code.ensure_loaded(Channel)
    assert {:module, Channel.Event} = Code.ensure_loaded(Channel.Event)

    assert function_exported?(Channel, :__struct__, 0)
    assert function_exported?(Channel.Event, :__struct__, 0)

    assert %{name: nil, topic: nil, events: []} = Channel.__struct__()
    assert %{event: nil, payload_name: nil, zod: nil} = Channel.Event.__struct__()
  end

  test "build/1 returns real Channel structs with Event structs" do
    discovery = %{
      "channels" => [
        %{
          "name" => "Ticket",
          "topic" => "ticket:*",
          "events" => [%{"event" => "created", "payload" => %{"type" => %{"kind" => "string"}}}]
        }
      ]
    }

    assert {:ok, [%Channel{name: "Ticket", topic: "ticket:*", events: [%Channel.Event{} = ev]}]} =
             Channel.build(discovery)

    assert ev.event == "created"
    assert ev.payload_name == "CreatedPayload"
  end
end
