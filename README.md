# atomvm-leaf

Demo app that turns an ESP32 into a **distributed Erlang leaf node on a
[LOLIPOP Zero Trust Link](https://ztna.lolipop.jp/) mesh**, running Elixir
on [AtomVM](https://www.atomvm.net/).

On boot the device:

1. joins WiFi (credentials baked in at build time from `WIFI_SSID` /
   `WIFI_PSK` env vars),
2. starts the on-device epmd and net_kernel as `leaf@<ip>`, so any BEAM
   node can `Node.connect/1` to a microcontroller,
3. joins the ZTL mesh via [atomvm_ztl](https://github.com/kentaro/atomvm_ztl)
   — unprovisioned devices run the browser device-authorization flow and
   print the approval URL/code on the serial console (also available to
   connected BEAM nodes by message, for devices deployed out of serial
   reach).

Proven end to end: an ESP32-D0WDQ6 DevKit appearing as an online `esp32`
peer (`100.64.x.x`) in a ZTL netmap next to laptops, phones, and Nerves
devices, while simultaneously answering distributed-Erlang pings as
`leaf@<lan-ip>`.

## Message protocol

From any OTP node (cookie `atomvm`):

```elixir
Node.set_cookie(:"leaf@<ip>", :atomvm)
Node.connect(:"leaf@<ip>")

send({:leaf, :"leaf@<ip>"}, {:ping, self()})
# => {:pong, :"leaf@<ip>", %{platform: :esp32, pings_served: 1, ...}}

send({:leaf, :"leaf@<ip>"}, {:ztl_status, self()})
# => {:ztl_status, :"leaf@<ip>", %{state: :connected, ip: {100, 64, 0, 2}, peers: [...]}}

send({:leaf, :"leaf@<ip>"}, {:auth_info, self()})
# => {:auth_info, :"leaf@<ip>", {:pending, %{code: "XXXX-YYYY", uri: "https://..."}}}
```

## Building and flashing

Requires a custom AtomVM ESP32 firmware with the
[atomvm_ztl](https://github.com/kentaro/atomvm_ztl) component compiled in —
see its README for the firmware build (sdkconfig requirements included).
Then:

```
WIFI_SSID=myssid WIFI_PSK=mypsk mix do compile --force + atomvm.packbeam
mix atomvm.esp32.flash   # or esptool write-flash 0x250000 atomvm_leaf.avm
```

The `.avm` contains the WiFi credentials, so it is gitignored — treat it
like a secret.

## License

Apache-2.0
