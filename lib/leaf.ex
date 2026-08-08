defmodule Leaf do
  @moduledoc """
  AtomVM app that turns an ESP32 into a distributed Erlang leaf node on
  a ZTL mesh.

  Boot sequence:

  1. Join WiFi — credentials are baked in at compile time from the
     `WIFI_SSID` / `WIFI_PSK` env vars.
  2. Start the on-device epmd and net_kernel as `leaf@<ip>` so any BEAM
     node can `Node.connect/1`.
  3. Join the ZTL mesh: if unprovisioned, run the browser device
     authorization flow and print the approval URL/code on the serial
     console.

  From an OTP node:

      Node.set_cookie(:"leaf@<ip>", :atomvm)
      Node.connect(:"leaf@<ip>")
      send({:leaf, :"leaf@<ip>"}, {:ping, self()})
      flush()  # => {:pong, :"leaf@<ip>", %{platform: :esp32, ...}}
      send({:leaf, :"leaf@<ip>"}, {:ztl_status, self()})
      flush()  # => {:ztl_status, :"leaf@<ip>", %{state: :connected, peers: [...]}}
  """

  @cookie "atomvm"

  @wifi_ssid System.get_env("WIFI_SSID")
  @wifi_psk System.get_env("WIFI_PSK")

  def start do
    :io.format(~c"atomvm-leaf: booting~n")

    case {@wifi_ssid, @wifi_psk} do
      {ssid, psk} when is_binary(ssid) and is_binary(psk) ->
        connect_wifi(:erlang.binary_to_list(ssid), :erlang.binary_to_list(psk))

      _ ->
        :io.format(
          ~c"atomvm-leaf: no WiFi credentials; rebuild with WIFI_SSID/WIFI_PSK set~n"
        )
    end
  end

  defp connect_wifi(ssid, psk) do
    creds = [{:ssid, ssid}, {:psk, psk}]

    case :network.wait_for_sta(creds, 30_000) do
      {:ok, {address, _netmask, _gateway}} ->
        :io.format(~c"atomvm-leaf: got IP ~p~n", [address])
        start_distribution(address)

      error ->
        :io.format(~c"atomvm-leaf: network error ~p, retrying~n", [error])
        :network.stop()
        Process.sleep(5_000)
        connect_wifi(ssid, psk)
    end
  end

  defp start_distribution({a, b, c, d}) do
    {:ok, _epmd} = :epmd.start_link([])

    name =
      :erlang.list_to_atom(
        :lists.flatten(:io_lib.format(~c"leaf@~B.~B.~B.~B", [a, b, c, d]))
      )

    {:ok, _net_kernel} = :net_kernel.start(name, %{name_domain: :longnames})
    :net_kernel.set_cookie(@cookie)
    :erlang.register(:leaf, self())

    :io.format(~c"atomvm-leaf: node ~p is up (cookie: ~s)~n", [node(), @cookie])
    start_ztl()
    loop(%{count: 0, auth: :none})
  end

  # Joins the ZTL mesh when the firmware has the atomvm_ztl NIFs; on the
  # stock AtomVM image the stub raises and we keep going without ZTL.
  # Unprovisioned devices run the device authorization flow in a helper
  # process so the main loop can hand the approval URL/code to any
  # connected BEAM node (send {:auth_info, from} to :leaf) — the serial
  # console may not be reachable where the device is deployed.
  defp start_ztl do
    try do
      if ZTL.provisioned?() do
        :io.format(~c"atomvm-leaf: ztl connect -> ~p~n", [ZTL.connect()])
      else
        main = self()

        spawn(fn ->
          result =
            ZTL.device_auth("atomvm-leaf", fn {code, uri, uri_complete} ->
              :io.format(~c"~n=== ZTL device authorization ===~n")
              :io.format(~c"  open:  ~s~n", [uri])
              :io.format(~c"  code:  ~s~n", [code])
              :io.format(~c"  (or open ~s)~n", [uri_complete])
              :io.format(~c"================================~n~n")
              send(main, {:auth_prompt, %{code: code, uri: uri, uri_complete: uri_complete}})
            end)

          send(main, {:auth_result, result})
        end)
      end
    catch
      _, _ -> :io.format(~c"atomvm-leaf: ztl nifs not in this firmware~n")
    end
  end

  defp ztl_status do
    try do
      %{state: ZTL.state(), ip: ZTL.vpn_ip(), peers: ZTL.peers()}
    catch
      _, _ -> :unavailable
    end
  end

  defp loop(state) do
    receive do
      {:ping, from} ->
        send(from, {:pong, node(), info(state.count)})
        :io.format(~c"atomvm-leaf: ponged ~p (#~B)~n", [from, state.count + 1])
        loop(%{state | count: state.count + 1})

      {:ztl_status, from} ->
        send(from, {:ztl_status, node(), ztl_status()})
        loop(state)

      {:auth_info, from} ->
        send(from, {:auth_info, node(), state.auth})
        loop(state)

      {:auth_prompt, prompt} ->
        loop(%{state | auth: {:pending, prompt}})

      {:auth_result, :ok} ->
        :io.format(~c"atomvm-leaf: ztl provisioned, connecting~n")
        :io.format(~c"atomvm-leaf: ztl connect -> ~p~n", [ZTL.connect()])
        loop(%{state | auth: :ok})

      {:auth_result, other} ->
        :io.format(~c"atomvm-leaf: ztl device auth failed: ~p~n", [other])
        loop(%{state | auth: {:failed, other}})

      {:say, text} ->
        :io.format(~c"atomvm-leaf: ~s~n", [text])
        loop(state)

      :quit ->
        :io.format(~c"atomvm-leaf: bye~n")

      other ->
        :io.format(~c"atomvm-leaf: got ~p~n", [other])
        loop(state)
    end
  end

  defp info(count) do
    %{
      platform: :atomvm.platform(),
      system_time_ms: :erlang.system_time(:millisecond),
      pings_served: count + 1,
      process_count: length(:erlang.processes())
    }
  end
end
