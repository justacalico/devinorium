# Run agents on other machines

Devinorium can use other computers as worker machines. Your main server keeps accounts, projects, history, and the interface. The worker machine runs the agent, files, Git operations, terminals, and browser sessions for projects assigned to it.

The app calls this feature machine sharing.

## Pair a machine on your network

On the computer that should run agents:

1. Install Devinorium if needed.
2. Open the desktop app on a workstation, or open the computer's own Devinorium server page on a headless machine.
3. Connect the app to your main server when the computer has a desktop client.
4. Go to **Settings → Servers → This computer**.
5. Choose **Let this computer run agents**.

When the app is connected to a remote main server, it tries to pair the computer for you. If automatic pairing is not available, keep the QR code or numeric code visible, then open **Settings → Servers → Machines → Pair machine** on the main server and finish pairing there.

Initial pairing requires the main server to reach the worker once, unless you use SSH setup. After pairing, the worker can keep an outbound connection to the main server. That means the main server does not need direct network access back into the worker later. If your main server is normally reached through a domain or tunnel, open the app through that same address before pairing so the worker learns the right address.

## Set up a remote machine with SSH

Use **Set up with SSH** in the pairing dialog when the machine is not discoverable on the local network. Devinorium checks the SSH host key, copies the server binary, starts machine sharing, and pairs the machine.

SSH setup supports Linux and macOS machines. Because the current server binary is copied to the machine, the machine must use a compatible operating system and CPU architecture. The SSH password or private key is used only for setup.

This is useful for a cloud host or a machine in another network. For a machine you own locally, QR pairing is usually easier.

## Use a paired machine

When creating a project, choose the machine that should run it. Agents, files, Git, worktrees, terminals, model listings, and browser sessions for that project run there.

A paired machine is listed under the name of the computer it runs on. Rename it from the machine entry when two computers would otherwise look the same. A name you set stays as you wrote it.

Isolated workspaces use that same pin. A thread set to Isolated runs its container on the Linux worker the project or thread is pinned to. The worker needs Incus. Turning the feature on from the main server asks each paired machine to prepare it. See [Isolated workspaces](isolated-workspaces.md).

A machine that stops answering is shown as offline. Check that the computer is awake and machine sharing is still enabled. Use **Repair** on the machine entry to probe it again. Use **Update machine** while the machine is online to install the latest Devinorium release and restart machine sharing. Machines running versions before remote update support need one manual update first.

Removing a machine revokes its access when it can be reached and removes the pairing from the main server. Projects assigned to it stop working until it is paired again.

## Manual worker setup

Manual mode is useful when you already manage the machine yourself. Run the server binary in worker mode:

```sh
devinorium-server --satellite --host 0.0.0.0 --port 7878 --node-name workstation
```

`--node-name` is optional. When you leave it out, the worker uses this computer's name. Use a reachable address and port, then pair that address from **Settings → Servers → Machines**. The worker prints a pairing code and rotates it while the machine remains unpaired. You can rename the machine after pairing.

A source build names the binary `devinorium` instead of `devinorium-server`.

## Desktop control

Agents can use the desktop of the machine running their thread when computer use is enabled on the main server. Each machine allows one active thread to control its desktop at a time.

macOS requires Screen Recording and Accessibility permission for the app or terminal running Devinorium. Linux Wayland support depends on the compositor and desktop portal.

To opt out on a worker machine, start it with computer use disabled:

```sh
DEVINORIUM_COMPUTER_USE=0 devinorium-server --satellite
```

## Security notes

A paired machine can execute agents and expose files, Git operations, terminals, and browser sessions to the main server owner. Pair only machines you control.

- Keep pairing codes private. They are short-lived setup credentials.
- Use trusted networks, Tailscale, or HTTPS when traffic leaves a trusted LAN.
- Remove unused machines from **Settings → Servers → Machines**.
- Turn off **Let this computer run agents** when a computer should no longer accept work.
- Machine management is owner-only. Other user accounts cannot pair machines or use projects assigned to them.
