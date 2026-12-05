defmodule OrbitalDynamics.CadenceImport.ConsumerConformance.Lifecycle do
  @moduledoc false
  # Runs one adapter callback in a monitored worker under a guardian and a
  # controller process, enforcing a single monotonic deadline and draining
  # every lifecycle message before returning.

  # Lifecycle processes keep their role under the public conformance module's key.
  @role_key_owner OrbitalDynamics.CadenceImport.ConsumerConformance
  @max_receive_interval_ms 60_000

  def monotonic_deadline(timeout) do
    System.monotonic_time() + System.convert_time_unit(timeout, :millisecond, :native)
  end

  def bounded_callback(deadline, callback) do
    if deadline_expired?(deadline) do
      :timeout
    else
      caller = self()
      message_ref = make_ref()
      message_tag = {__MODULE__, :bounded_callback, message_ref}

      {guardian, guardian_ref} =
        spawn_monitor(fn ->
          lifecycle_guardian(caller, message_tag, deadline, callback)
        end)

      await_lifecycle_ready(guardian, guardian_ref, message_tag)
    end
  end

  defp await_lifecycle_ready(guardian, guardian_ref, message_tag) do
    receive do
      {^message_tag, :lifecycle_ready, ^guardian, controller} ->
        controller_ref = Process.monitor(controller)
        send(guardian, {message_tag, :request_ready, self()})

        await_lifecycle_outcome(%{
          controller: controller,
          controller_down: nil,
          controller_ref: controller_ref,
          guardian: guardian,
          guardian_down: nil,
          guardian_ref: guardian_ref,
          message_tag: message_tag
        })

      {:DOWN, ^guardian_ref, :process, ^guardian, reason} ->
        Process.demonitor(guardian_ref, [:flush])
        drain_request_lifecycle_messages(message_tag)
        {:controller_death, reason}
    end
  end

  defp await_lifecycle_outcome(state) do
    receive do
      {message_tag, :controller_result, controller, outcome}
      when message_tag == state.message_tag and controller == state.controller ->
        await_lifecycle_shutdown(state, outcome)

      {message_tag, :controller_cleanup, controller, outcome}
      when message_tag == state.message_tag and controller == state.controller ->
        await_lifecycle_shutdown(state, outcome)

      {:DOWN, controller_ref, :process, controller, reason}
      when controller_ref == state.controller_ref and controller == state.controller ->
        state
        |> Map.put(:controller_down, reason)
        |> lifecycle_down_or_continue()

      {:DOWN, guardian_ref, :process, guardian, reason}
      when guardian_ref == state.guardian_ref and guardian == state.guardian ->
        state
        |> Map.put(:guardian_down, reason)
        |> lifecycle_down_or_continue()
    end
  end

  defp lifecycle_down_or_continue(%{controller_down: nil} = state),
    do: await_lifecycle_outcome(state)

  defp lifecycle_down_or_continue(%{guardian_down: nil} = state),
    do: await_lifecycle_outcome(state)

  defp lifecycle_down_or_continue(state) do
    reason = state.controller_down || state.guardian_down
    finish_request_lifecycle(state)
    {:controller_death, reason}
  end

  defp await_lifecycle_shutdown(state, outcome) do
    cond do
      state.controller_down == nil ->
        receive do
          {:DOWN, controller_ref, :process, controller, reason}
          when controller_ref == state.controller_ref and controller == state.controller ->
            await_lifecycle_shutdown(Map.put(state, :controller_down, reason), outcome)

          {:DOWN, guardian_ref, :process, guardian, reason}
          when guardian_ref == state.guardian_ref and guardian == state.guardian ->
            await_lifecycle_shutdown(Map.put(state, :guardian_down, reason), outcome)
        end

      state.guardian_down == nil ->
        receive do
          {:DOWN, guardian_ref, :process, guardian, reason}
          when guardian_ref == state.guardian_ref and guardian == state.guardian ->
            await_lifecycle_shutdown(Map.put(state, :guardian_down, reason), outcome)
        end

      true ->
        finish_request_lifecycle(state)
        outcome
    end
  end

  defp finish_request_lifecycle(state) do
    Process.demonitor(state.controller_ref, [:flush])
    Process.demonitor(state.guardian_ref, [:flush])
    drain_request_lifecycle_messages(state.message_tag)
    :ok
  end

  defp lifecycle_guardian(caller, message_tag, deadline, callback) do
    Process.put({@role_key_owner, :bounded_lifecycle_role}, :guardian)
    caller_ref = Process.monitor(caller)
    guardian = self()

    {controller, controller_ref} =
      spawn_monitor(fn ->
        lifecycle_controller(caller, guardian, message_tag, deadline)
      end)

    send(caller, {message_tag, :lifecycle_ready, guardian, controller})

    guardian_loop(%{
      armed: false,
      callback: callback,
      caller: caller,
      caller_down: false,
      caller_ref: caller_ref,
      controller: controller,
      controller_down: false,
      controller_ready: false,
      controller_ref: controller_ref,
      deadline: deadline,
      deadline_notified: false,
      finalized: false,
      message_tag: message_tag,
      request_ready: false,
      worker: nil,
      worker_ref: nil
    })
  end

  defp guardian_loop(state) do
    state = state |> guardian_maybe_arm_controller() |> guardian_maybe_start_worker()

    receive do
      {message_tag, :request_ready, caller}
      when message_tag == state.message_tag and caller == state.caller ->
        guardian_loop(%{state | request_ready: true})

      {message_tag, :controller_ready, controller}
      when message_tag == state.message_tag and controller == state.controller ->
        guardian_loop(%{state | controller_ready: true})

      {message_tag, :worker_booted, worker}
      when message_tag == state.message_tag and worker == state.worker ->
        send(state.controller, {state.message_tag, :worker_ready, worker})
        guardian_loop(%{state | callback: nil})

      {message_tag, :controller_finalize, controller}
      when message_tag == state.message_tag and controller == state.controller ->
        state = guardian_cleanup_worker(state)
        send(controller, {state.message_tag, :guardian_cleaned, self()})
        guardian_loop(%{state | finalized: true})

      {:DOWN, caller_ref, :process, caller, _reason}
      when caller_ref == state.caller_ref and caller == state.caller ->
        state = guardian_cleanup_worker(%{state | caller_down: true})
        send(state.controller, {state.message_tag, :caller_down, self()})
        guardian_loop(state)

      {:DOWN, controller_ref, :process, controller, reason}
      when controller_ref == state.controller_ref and controller == state.controller ->
        guardian_controller_down(state, reason)

      {:DOWN, worker_ref, :process, worker, _reason}
      when worker_ref == state.worker_ref and worker == state.worker ->
        Process.demonitor(worker_ref, [:flush])
        guardian_loop(%{state | worker: nil, worker_ref: nil})
    after
      receive_interval(state.deadline) ->
        guardian_loop(guardian_check_deadline(state))
    end
  end

  defp guardian_maybe_arm_controller(state) do
    if state.controller_ready and state.request_ready and not state.armed do
      send(state.controller, {state.message_tag, :controller_armed, self()})
      %{state | armed: true}
    else
      state
    end
  end

  defp guardian_maybe_start_worker(state) do
    cond do
      state.finalized or state.caller_down or state.worker != nil or
          not state.armed ->
        guardian_check_deadline(state)

      deadline_expired?(state.deadline) ->
        guardian_check_deadline(state)

      true ->
        guardian = self()

        {worker, worker_ref} =
          spawn_monitor(fn ->
            lifecycle_worker(
              guardian,
              state.controller,
              state.message_tag,
              state.callback
            )
          end)

        %{state | worker: worker, worker_ref: worker_ref}
    end
  end

  defp guardian_check_deadline(%{armed: false} = state), do: state
  defp guardian_check_deadline(%{deadline_notified: true} = state), do: state

  defp guardian_check_deadline(state) do
    if deadline_expired?(state.deadline) do
      send(state.controller, {state.message_tag, :guardian_deadline, self()})

      state
      |> Map.put(:deadline_notified, true)
      |> guardian_cleanup_worker()
    else
      state
    end
  end

  defp guardian_controller_down(state, reason) do
    state = guardian_cleanup_worker(%{state | controller_down: true})

    if not state.finalized and not state.caller_down and Process.alive?(state.caller) do
      send(
        state.caller,
        {state.message_tag, :controller_cleanup, state.controller, {:controller_death, reason}}
      )
    end

    guardian_cleanup_and_exit(state)
  end

  defp guardian_cleanup_worker(%{worker: nil} = state), do: state

  defp guardian_cleanup_worker(state) do
    Process.exit(state.worker, :kill)

    receive do
      {:DOWN, worker_ref, :process, worker, _reason}
      when worker_ref == state.worker_ref and worker == state.worker ->
        :ok
    end

    Process.demonitor(state.worker_ref, [:flush])
    %{state | callback: nil, worker: nil, worker_ref: nil}
  end

  defp guardian_cleanup_and_exit(state) do
    Process.demonitor(state.caller_ref, [:flush])
    Process.demonitor(state.controller_ref, [:flush])
    drain_guardian_messages(state.message_tag)
    :ok
  end

  defp lifecycle_controller(caller, guardian, message_tag, deadline) do
    Process.put({@role_key_owner, :bounded_lifecycle_role}, :controller)
    caller_ref = Process.monitor(caller)
    guardian_ref = Process.monitor(guardian)
    send(guardian, {message_tag, :controller_ready, self()})

    controller_loop(%{
      armed: false,
      caller: caller,
      caller_down: false,
      caller_ref: caller_ref,
      deadline: deadline,
      guardian: guardian,
      guardian_down: false,
      guardian_ref: guardian_ref,
      message_tag: message_tag,
      pending_outcome: nil,
      worker: nil,
      worker_ref: nil
    })
  end

  defp controller_loop(state) do
    if state.armed and deadline_expired?(state.deadline) do
      controller_finish(state, :timeout, not state.caller_down)
    else
      receive do
        {message_tag, :controller_armed, guardian}
        when message_tag == state.message_tag and guardian == state.guardian ->
          controller_loop(%{state | armed: true})

        {message_tag, :worker_ready, worker} when message_tag == state.message_tag ->
          worker_ref = Process.monitor(worker)
          state = %{state | worker: worker, worker_ref: worker_ref}

          cond do
            state.caller_down or not Process.alive?(state.caller) ->
              controller_finish(%{state | caller_down: true}, :timeout, false)

            deadline_expired?(state.deadline) ->
              controller_finish(state, :timeout, true)

            state.guardian_down ->
              controller_finish(state, {:controller_death, :guardian_down}, true)

            state.pending_outcome != nil ->
              controller_finish(state, state.pending_outcome, true)

            true ->
              send(worker, {state.message_tag, :execute, self()})
              controller_loop(state)
          end

        {message_tag, :worker_result, worker, outcome}
        when message_tag == state.message_tag and
               (state.worker == nil or worker == state.worker) ->
          if state.worker == nil do
            controller_loop(%{state | pending_outcome: outcome})
          else
            outcome = if deadline_expired?(state.deadline), do: :timeout, else: outcome
            controller_finish(state, outcome, not state.caller_down)
          end

        {message_tag, :guardian_deadline, guardian}
        when message_tag == state.message_tag and guardian == state.guardian ->
          controller_finish(state, :timeout, not state.caller_down)

        {message_tag, :caller_down, guardian}
        when message_tag == state.message_tag and guardian == state.guardian ->
          controller_finish(%{state | caller_down: true}, :timeout, false)

        {:DOWN, caller_ref, :process, caller, _reason}
        when caller_ref == state.caller_ref and caller == state.caller ->
          controller_finish(%{state | caller_down: true}, :timeout, false)

        {:DOWN, guardian_ref, :process, guardian, reason}
        when guardian_ref == state.guardian_ref and guardian == state.guardian ->
          controller_finish(
            %{state | guardian_down: true},
            {:controller_death, reason},
            not state.caller_down
          )

        {:DOWN, worker_ref, :process, worker, reason}
        when worker_ref == state.worker_ref and worker == state.worker ->
          controller_worker_down(state, reason)
      after
        controller_receive_interval(state) ->
          controller_loop(state)
      end
    end
  end

  defp controller_receive_interval(%{armed: false}), do: @max_receive_interval_ms
  defp controller_receive_interval(state), do: receive_interval(state.deadline)

  defp controller_worker_down(state, reason) do
    outcome =
      cond do
        state.caller_down or not Process.alive?(state.caller) ->
          :caller_down

        deadline_expired?(state.deadline) ->
          :timeout

        true ->
          receive do
            {message_tag, :worker_result, worker, worker_outcome}
            when message_tag == state.message_tag and worker == state.worker ->
              worker_outcome
          after
            0 -> {:worker_death, reason}
          end
      end

    Process.demonitor(state.worker_ref, [:flush])
    state = %{state | worker: nil, worker_ref: nil}

    case outcome do
      :caller_down -> controller_finish(%{state | caller_down: true}, :timeout, false)
      other -> controller_finish(state, other, true)
    end
  end

  defp controller_finish(state, outcome, deliver?) do
    state = controller_cleanup_worker(state)

    {state, deliver?} =
      if state.guardian_down do
        {state, deliver?}
      else
        send(state.guardian, {state.message_tag, :controller_finalize, self()})
        await_guardian_cleanup(state, deliver?)
      end

    Process.demonitor(state.caller_ref, [:flush])
    Process.demonitor(state.guardian_ref, [:flush])
    drain_controller_messages(state.message_tag)

    if deliver? and not state.caller_down and Process.alive?(state.caller) do
      send(state.caller, {state.message_tag, :controller_result, self(), outcome})
    end

    :ok
  end

  defp controller_cleanup_worker(%{worker: nil} = state), do: state

  defp controller_cleanup_worker(state) do
    Process.exit(state.worker, :kill)

    receive do
      {:DOWN, worker_ref, :process, worker, _reason}
      when worker_ref == state.worker_ref and worker == state.worker ->
        :ok
    end

    Process.demonitor(state.worker_ref, [:flush])
    drain_worker_results(state.message_tag, state.worker)
    %{state | worker: nil, worker_ref: nil}
  end

  defp await_guardian_cleanup(state, deliver?) do
    receive do
      {message_tag, :guardian_cleaned, guardian}
      when message_tag == state.message_tag and guardian == state.guardian ->
        {state, deliver?}

      {:DOWN, caller_ref, :process, caller, _reason}
      when caller_ref == state.caller_ref and caller == state.caller ->
        await_guardian_cleanup(%{state | caller_down: true}, false)

      {:DOWN, guardian_ref, :process, guardian, _reason}
      when guardian_ref == state.guardian_ref and guardian == state.guardian ->
        {%{state | guardian_down: true}, deliver?}
    end
  end

  defp lifecycle_worker(guardian, controller, message_tag, callback) do
    guardian_ref = Process.monitor(guardian)
    controller_ref = Process.monitor(controller)
    send(guardian, {message_tag, :worker_booted, self()})

    receive do
      {^message_tag, :execute, ^controller} ->
        outcome =
          try do
            {:returned, callback.()}
          rescue
            exception -> {:exception, exception_name(exception)}
          catch
            :throw, _reason -> :throw
            :exit, _reason -> :exit
          end

        send(controller, {message_tag, :worker_result, self(), outcome})

      {:DOWN, ^guardian_ref, :process, ^guardian, _reason} ->
        :ok

      {:DOWN, ^controller_ref, :process, ^controller, _reason} ->
        :ok
    end
  end

  defp drain_worker_results(message_tag, worker) do
    receive do
      {^message_tag, :worker_result, ^worker, _outcome} ->
        drain_worker_results(message_tag, worker)
    after
      0 -> :ok
    end
  end

  defp drain_request_lifecycle_messages(message_tag) do
    receive do
      {^message_tag, _kind, _one} -> drain_request_lifecycle_messages(message_tag)
      {^message_tag, _kind, _one, _two} -> drain_request_lifecycle_messages(message_tag)
    after
      0 -> :ok
    end
  end

  defp drain_guardian_messages(message_tag) do
    receive do
      {^message_tag, _kind, _one} -> drain_guardian_messages(message_tag)
      {^message_tag, _kind, _one, _two} -> drain_guardian_messages(message_tag)
    after
      0 -> :ok
    end
  end

  defp drain_controller_messages(message_tag) do
    receive do
      {^message_tag, _kind, _one} -> drain_controller_messages(message_tag)
      {^message_tag, _kind, _one, _two} -> drain_controller_messages(message_tag)
    after
      0 -> :ok
    end
  end

  defp deadline_expired?(deadline), do: System.monotonic_time() >= deadline

  defp receive_interval(deadline) do
    remaining = deadline - System.monotonic_time()

    remaining
    |> System.convert_time_unit(:native, :millisecond)
    |> max(1)
    |> min(@max_receive_interval_ms)
  end

  def exception_name(%{__struct__: module}) when is_atom(module), do: Atom.to_string(module)
end
