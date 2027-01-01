# Isolated workspaces

Open Settings and turn on Isolated workspaces. That is the whole setup. New threads can then run in a private Linux container on the machine the thread is pinned to.

The switch installs and starts Incus when this computer can. If it cannot, the error is one sentence. A paired Linux machine counts. Windows and macOS apps keep the switch and send the container to that Linux machine. The Docker hub image does not run containers.

The composer shows Isolated or This machine. That pin is yours. The agent does not pick it. Files and git stay on the thread's worktree. The agent process, its shell, and its screen stay in the container. A new thread uses Isolated when that machine can run one. If it cannot, the thread stays on the machine instead of failing to open.

A finished reply leaves the container in place. Deleting the thread, deleting the project, or the worktree cleanup removes it.

The container screen in the thread is watch-only. It updates on its own. Taking over the screen is not part of this version.

Isolated threads do not get this computer's desktop tools, @machine, local stdio MCP servers, or a terminal on the host. Git hooks inside that worktree are not run.

The first isolated message on a machine builds one image. That can take a few minutes and needs a network. Later threads reuse it.

See [Deploying Devinorium](deployment.md) for the service account and [Run agents on other machines](federation.md) for a paired Linux worker.
