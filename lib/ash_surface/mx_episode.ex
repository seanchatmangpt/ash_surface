defmodule AshSurface.MXEpisode do
  @moduledoc """
  Composed Machine Experience (MX) closed-loop episode (mx-episode-schema@v26.10.8).

  `compose/1` binds the already-content-addressed parts of one closed loop —
  the observation digest, the PlanningEpisode, the MX receipt hash, the Event,
  the admitted `AshSurface.Surface` digest, and the repo/head + CalVer
  identities — into the episode shape frozen at
  `test/ash_surface/mx_closed_loop_episode_test.exs` (step 8): the thirteen
  top-level mx-episode-schema fields. `observed_transitions` carries one
  content-addressed witness per `selected_decomposition` step, extending the
  repo's own deep-test binding precedent (observe + actuate + emit_event) with
  project_candidates and authorize_candidate so every decomposition step is
  witnessed (finish-experience-023).

  The mx-episode-schema verifier is vendored in-repo at
  `priv/verifier/verify_closure_episode.py` (re-bound from repo-closure@v26.9.13
  to v26.10.8). `verify_file/1` and `verify/1` run it unconditionally: the
  previous arrangement pointed tests at an external marketplace checkout
  guarded by `if File.exists?/1`, where an absent checkout silently skipped the
  independent check (fail-open). There is no external dependency and no skip
  path. `validate/1` mirrors the same schema law in pure Elixir.
  """

  alias AshSurface.Event
  alias AshSurface.Observation
  alias AshSurface.PlanningEpisode
  alias AshSurface.Surface

  @calver "v" <> AshSurface.schema_version()
  @verifier_relative_path "priv/verifier/verify_closure_episode.py"

  @required_compose_keys ~w(observation planning_episode event surface receipt_hash
    subject_repo subject_head consequence_id)a

  @required_fields ~w(episode_id subject_repo subject_head pattern_version
    domain_version hddl_version fond_version verifier_version
    selected_decomposition observed_transitions cost_score receipt_hash
    resulting_standing)a

  @calver_fields ~w(pattern_version domain_version hddl_version fond_version
    verifier_version)a

  @resulting_standings ~w(ALIVE PARTIAL_ALIVE BLOCKED BUILD_BROKEN UNSUPPORTED)

  @selected_decomposition ~w(observe_state project_candidates authorize_candidate
    actuate_brce emit_event)

  @non_empty_binary_fields ~w(episode_id subject_repo subject_head)

  @typedoc "A composed mx-episode-schema record: a JSON-ready string-keyed map."
  @type episode :: %{optional(String.t()) => term()}

  @verifier_timeout_ms 30_000

  @type verify_result ::
          {:ok, :valid}
          | {:error, {code :: String.t(), message :: String.t()}}
          | {:error, term()}

  @doc "The CalVer identity bound into every composed episode (v-prefixed)."
  @spec calver() :: String.t()
  def calver, do: @calver

  @doc "The thirteen mx-episode-schema required top-level fields (string names)."
  @spec required_fields() :: [String.t()]
  def required_fields, do: Enum.map(@required_fields, &Atom.to_string/1)

  @doc "The frozen five-step decomposition each observed transition witnesses."
  @spec selected_decomposition() :: [String.t()]
  def selected_decomposition, do: @selected_decomposition

  @doc """
  Path of the vendored mx-episode-schema verifier inside this OTP application.
  """
  @spec verifier_path() :: String.t()
  def verifier_path, do: Application.app_dir(:ash_surface, @verifier_relative_path)

  @doc """
  Composes the closed-loop episode from its already-content-addressed parts.

  Required input keys: `:observation` (%AshSurface.Observation{}),
  `:planning_episode` (%AshSurface.PlanningEpisode{}), `:event`
  (%AshSurface.Event{}), `:surface` (%AshSurface.Surface{}), `:receipt_hash`
  (the MX dispatch receipt's content-addressed hash), `:subject_repo`,
  `:subject_head`, `:consequence_id` (the Ash record id the actuate step
  produced), `:resulting_standing`, and `:cost_score`. Optional:
  `:episode_id`, or `:date` + `:sequence` to compose the default
  `MXEpisode/<UTC-date>/<zero-padded sequence>` identity.
  Atom or string keys are both accepted.

  The composed episode must satisfy the loop's binding law: the emitted event's
  `subject_ref` equals the observation's `exact_subject`, and the surface
  digest is the 128-hex lowercase `sha512:` content address. Anything else is
  refused — never silently composed.

  ## Examples

      iex> observation = AshSurface.Observation.create("sp:ticket:42", %{"status" => "open"})
      iex> planning = AshSurface.PlanningEpisode.create("ws:42", planner_identity: "ash_pplan", policy_identity: "pol:1")
      iex> event = AshSurface.Event.create(observation.exact_subject, 1, "state.changed")
      iex> surface = %AshSurface.Surface{manifest: %{}, contract: %{}, action_ids: [],
      ...> digest: AshSurface.contract_digest(%{})}
      iex> {:ok, episode} = AshSurface.MXEpisode.compose(%{
      ...> observation: observation,
      ...> planning_episode: planning,
      ...> event: event,
      ...> surface: surface,
      ...> receipt_hash: "sha512:" <> String.duplicate("7", 128),
      ...> subject_repo: "zoela_phx",
      ...> subject_head: "9a1b2c",
      ...> consequence_id: "t1",
      ...> resulting_standing: "ALIVE",
      ...> cost_score: 1.0,
      ...> episode_id: "MXEpisode/2026-09-17/000042"})
      iex> {episode["episode_id"], episode["resulting_standing"], episode["cost_score"]}
      {"MXEpisode/2026-09-17/000042", "ALIVE", 1.0}
      iex> Enum.map(episode["observed_transitions"], & &1["step"])
      ["observe", "project_candidates", "authorize_candidate", "actuate", "emit_event"]
      iex> [observe, _, authorize, actuate, emit] = episode["observed_transitions"]
      iex> {observe["state_digest"] == observation.state_digest, authorize["surface_digest"] == surface.digest, actuate["consequence_id"], emit["subject_ref"]}
      {true, true, "t1", "sp:ticket:42"}

      Missing parts are refused, never silently composed:

      iex> AshSurface.MXEpisode.compose(%{"observation" => "not-a-struct"})
      {:error, {:missing_compose_fields, [:planning_episode, :event, :surface, :receipt_hash, :subject_repo, :subject_head, :consequence_id]}}

      An event unbound to the observation's exact subject violates the loop's
      binding law (each example is self-contained):

      iex> observation = AshSurface.Observation.create("sp:ticket:42", %{"status" => "open"})
      iex> unbound = AshSurface.Event.create("sp:other", 1, "state.changed")
      iex> surface = %AshSurface.Surface{manifest: %{}, contract: %{}, action_ids: [], digest: AshSurface.contract_digest(%{})}
      iex> planning = AshSurface.PlanningEpisode.create("ws:42", planner_identity: "ash_pplan", policy_identity: "pol:1")
      iex> AshSurface.MXEpisode.compose(%{observation: observation, planning_episode: planning, event: unbound, surface: surface, receipt_hash: "sha512:" <> String.duplicate("7", 128), subject_repo: "r", subject_head: "h", consequence_id: "c"})
      {:error, {:subject_binding_violation, "sp:other"}}
  """
  @spec compose(term()) :: {:ok, episode()} | {:error, term()}
  def compose(input)

  def compose(input) when is_map(input) do
    with {:ok, input} <- require_keys(input),
         {:ok, observation} <- fetch_struct(input, :observation, Observation),
         {:ok, planning_episode} <- fetch_struct(input, :planning_episode, PlanningEpisode),
         {:ok, event} <- fetch_struct(input, :event, Event),
         {:ok, surface} <- fetch_struct(input, :surface, Surface),
         {:ok, receipt_hash} <- fetch_binary(input, :receipt_hash),
         :ok <- verify_receipt_hash(receipt_hash),
         {:ok, subject_repo} <- fetch_binary(input, :subject_repo),
         {:ok, subject_head} <- fetch_binary(input, :subject_head),
         {:ok, consequence_id} <- fetch_binary(input, :consequence_id),
         :ok <- verify_subject_binding(observation, event),
         :ok <- verify_surface_digest(surface),
         {:ok, standing} <- fetch_standing(input),
         {:ok, cost_score} <- fetch_cost_score(input),
         {:ok, episode_id} <- fetch_episode_id(input) do
      {:ok,
       %{
         "episode_id" => episode_id,
         "subject_repo" => subject_repo,
         "subject_head" => subject_head,
         "pattern_version" => @calver,
         "domain_version" => @calver,
         "hddl_version" => @calver,
         "fond_version" => @calver,
         "verifier_version" => @calver,
         "selected_decomposition" => @selected_decomposition,
         "observed_transitions" => [
           %{"step" => "observe", "state_digest" => observation.state_digest},
           %{
             "step" => "project_candidates",
             "planning_episode_id" => planning_episode.episode_id,
             "authority_ceiling" => Atom.to_string(planning_episode.authority_ceiling)
           },
           %{
             "step" => "authorize_candidate",
             "surface_digest" => surface.digest,
             "marketplace_identity" => surface.contract["marketplaceIdentity"]
           },
           %{
             "step" => "actuate",
             "outcome" => actuate_outcome(standing),
             "consequence_id" => consequence_id
           },
           %{
             "step" => "emit_event",
             "event_id" => event.event_id,
             "subject_ref" => event.subject_ref,
             "state_digest" => event.state_digest
           }
         ],
         "cost_score" => cost_score,
         "receipt_hash" => receipt_hash,
         "resulting_standing" => standing
       }}
    end
  end

  def compose(input), do: {:error, {:compose_input_must_be_a_map, input}}

  @doc """
  Pure-Elixir mirror of the vendored mx-episode-schema law: required fields,
  CalVer bindings, standing vocabulary, non-empty identities, canonical
  `sha512:` receipt hash, numeric cost, decomposition match, and non-empty
  transitions. Takes the JSON-shaped (string-keyed) episode.
  """
  @spec validate(term()) :: :ok | {:error, term()}
  def validate(episode) when is_map(episode) do
    present = Map.keys(episode) |> Enum.map(&key_string/1)
    missing = Enum.sort(required_fields() -- present)

    with :ok <- check_missing_fields(missing),
         :ok <- calver_drift(episode),
         :ok <- standing_check(episode),
         :ok <- non_empty_binary_fields_check(episode),
         :ok <- receipt_hash_check(episode),
         :ok <- cost_score_check(episode),
         :ok <- selected_decomposition_check(episode) do
      observed_transitions_check(episode)
    end
  end

  def validate(_episode), do: {:error, :episode_must_be_a_map}

  @doc """
  Runs the vendored in-repo mx-episode-schema verifier against a JSON file.

  `{:ok, :valid}` only when the verifier exits 0 and reports VALID. Any other
  verifier code is an `{:error, {code, message}}` — never skipped, never
  approximated.

  Bounded: a verifier that does not answer within `:timeout` ms (default
  #{@verifier_timeout_ms}) is `{:error, {:verifier_timeout, ms}}` — never an
  unbounded wait, never a pass.
  """
  @spec verify_file(String.t(), keyword()) :: verify_result()
  def verify_file(episode_path, opts \\ []) when is_binary(episode_path) do
    timeout = Keyword.get(opts, :timeout, @verifier_timeout_ms)

    with :ok <- validate_timeout(timeout),
         {:ok, python} <- python_executable(),
         {:ok, {output, exit_code}} <- run_verifier(python, episode_path, timeout) do
      report_verifier_result(output, exit_code)
    end
  end

  @doc """
  Encodes an episode to JSON and runs the vendored in-repo verifier on it
  (round trip). Same result contract (and `:timeout` option) as
  `verify_file/2`.

  An episode that cannot be JSON-encoded is `{:error,
  {:episode_not_json_encodable, reason}}`, never a raise. The scratch file
  carries an unguessable name and is created exclusively (O_EXCL), so a
  pre-planted file or symlink in the shared tmp dir is refused rather than
  followed or overwritten.
  """
  @spec verify(term(), keyword()) :: verify_result()
  def verify(episode, opts \\ [])

  def verify(episode, opts) when is_map(episode) do
    with {:ok, json} <- encode_episode(episode),
         {:ok, tmp_path} <- write_exclusive_tmp(json) do
      try do
        verify_file(tmp_path, opts)
      after
        File.rm(tmp_path)
      end
    end
  end

  def verify(episode, _opts), do: {:error, {:episode_must_be_a_map, episode}}

  defp encode_episode(episode) do
    case Jason.encode(episode) do
      {:ok, json} -> {:ok, json}
      {:error, reason} -> {:error, {:episode_not_json_encodable, reason}}
    end
  rescue
    error in Protocol.UndefinedError -> {:error, {:episode_not_json_encodable, error}}
  end

  defp write_exclusive_tmp(json) do
    name =
      "mx_episode_verify-" <> Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)

    tmp_path = Path.join(System.tmp_dir!(), name <> ".json")

    case File.open(tmp_path, [:write, :exclusive, :binary]) do
      {:ok, device} ->
        try do
          IO.binwrite(device, json)
        after
          File.close(device)
        end

        {:ok, tmp_path}

      {:error, reason} ->
        {:error, {:verifier_tmp_unwritable, tmp_path, reason}}
    end
  end

  # ---------------------------------------------------------------------------
  # compose internals
  # ---------------------------------------------------------------------------

  defp require_keys(input) do
    missing = Enum.filter(@required_compose_keys, fn key -> fetch(input, key) == :error end)

    if missing == [] do
      {:ok, input}
    else
      {:error, {:missing_compose_fields, missing}}
    end
  end

  defp fetch_struct(input, key, module) do
    with {:ok, value} <- fetch(input, key) do
      if is_struct(value, module) do
        {:ok, value}
      else
        {:error, {:invalid_compose_input, key, module}}
      end
    end
  end

  defp fetch_binary(input, key) do
    case fetch(input, key) do
      {:ok, value} when is_binary(value) and value != "" -> {:ok, value}
      {:ok, ""} -> {:error, {:invalid_compose_input, key, {:expected_non_empty_binary, ""}}}
      {:ok, value} -> {:error, {:invalid_compose_input, key, {:expected_binary, value}}}
      :error -> {:error, {:missing_compose_fields, [key]}}
    end
  end

  defp verify_receipt_hash(receipt_hash) do
    if AshSurface.Vocabulary.sha512_digest?(receipt_hash) do
      :ok
    else
      {:error, {:invalid_receipt_hash, receipt_hash}}
    end
  end

  # The loop's subject-binding law (deep-test precedent): every emitted event
  # binds back to the observation's exact subject. Empty or nil refs cannot
  # satisfy equality.
  defp verify_subject_binding(
         %Observation{exact_subject: subject},
         %Event{subject_ref: ref}
       )
       when is_binary(subject) and subject != "" and is_binary(ref) and ref != "" and
              ref == subject do
    :ok
  end

  defp verify_subject_binding(%Observation{}, %Event{subject_ref: ref}) do
    {:error, {:subject_binding_violation, ref}}
  end

  # The surface digest is a content address; an episode must never bind a
  # non-canonical one.
  #
  # Format first (typed `:invalid_surface_digest`), then the trust boundary:
  # the digest must be the recomputed content address of the surface's own
  # contract (`:surface_digest_mismatch`) — a well-formed but forged digest
  # is never bound into an episode.
  defp verify_surface_digest(%Surface{digest: digest} = surface) do
    if AshSurface.Vocabulary.sha512_digest?(digest) do
      AshSurface.verify_surface_digest(surface)
    else
      {:error, {:invalid_surface_digest, digest}}
    end
  end

  defp fetch_standing(input) do
    case fetch(input, :resulting_standing) do
      {:ok, atom} when is_atom(atom) ->
        validate_standing(Atom.to_string(atom))

      {:ok, other} ->
        validate_standing(other)

      :error ->
        {:error, {:missing_compose_fields, [:resulting_standing]}}
    end
  end

  defp validate_standing(value) do
    if value in @resulting_standings do
      {:ok, value}
    else
      {:error, {:invalid_standing, value}}
    end
  end

  defp fetch_cost_score(input) do
    case fetch(input, :cost_score) do
      {:ok, score} when is_number(score) -> {:ok, score}
      {:ok, other} -> {:error, {:invalid_compose_input, :cost_score, {:expected_number, other}}}
      :error -> {:error, {:missing_compose_fields, [:cost_score]}}
    end
  end

  defp fetch_episode_id(input) do
    case fetch(input, :episode_id) do
      {:ok, id} when is_binary(id) and id != "" ->
        {:ok, id}

      {:ok, ""} ->
        {:error, {:invalid_compose_input, :episode_id, {:expected_non_empty_binary, ""}}}

      {:ok, other} ->
        {:error, {:invalid_compose_input, :episode_id, {:expected_binary, other}}}

      :error ->
        {:ok, default_episode_id(input)}
    end
  end

  defp actuate_outcome("ALIVE"), do: "pass"
  defp actuate_outcome("PARTIAL_ALIVE"), do: "pass"
  defp actuate_outcome("BLOCKED"), do: "blocked"
  defp actuate_outcome("BUILD_BROKEN"), do: "blocked"
  defp actuate_outcome("UNSUPPORTED"), do: "refused"

  defp default_episode_id(input) do
    date =
      case fetch(input, :date) do
        {:ok, %Date{} = date} -> Date.to_iso8601(date)
        {:ok, string} when is_binary(string) -> string
        _ -> Date.utc_today() |> Date.to_iso8601()
      end

    sequence =
      case fetch(input, :sequence) do
        {:ok, number} when is_integer(number) and number >= 0 ->
          number |> Integer.to_string() |> String.pad_leading(6, "0")

        _ ->
          "000001"
      end

    "MXEpisode/#{date}/#{sequence}"
  end

  # Atom-key input is canonical; string-key input is the JSON dialect.
  defp fetch(input, key) when is_atom(key) do
    case Map.fetch(input, key) do
      {:ok, _} = ok -> ok
      :error -> Map.fetch(input, Atom.to_string(key))
    end
  end

  # ---------------------------------------------------------------------------
  # validate internals (pure-Elixir mx-episode-schema mirror)
  # ---------------------------------------------------------------------------

  defp check_missing_fields([]), do: :ok
  defp check_missing_fields(missing), do: {:error, {:missing_fields, missing}}

  defp calver_drift(episode) do
    Enum.find_value(@calver_fields, :ok, fn field ->
      name = Atom.to_string(field)
      value = Map.get(episode, name)

      if value == @calver, do: nil, else: {:error, {:calver_mismatch, name, value}}
    end)
  end

  defp standing_check(episode) do
    standing = Map.get(episode, "resulting_standing")

    if standing in @resulting_standings, do: :ok, else: {:error, {:invalid_standing, standing}}
  end

  defp non_empty_binary_fields_check(episode) do
    Enum.find_value(@non_empty_binary_fields, :ok, fn field ->
      value = Map.get(episode, field)

      if is_binary(value) and value != "" do
        nil
      else
        {:error, {:invalid_field, field, value}}
      end
    end)
  end

  defp receipt_hash_check(episode) do
    verify_receipt_hash(Map.get(episode, "receipt_hash"))
  end

  defp cost_score_check(episode) do
    value = Map.get(episode, "cost_score")
    if is_number(value), do: :ok, else: {:error, {:invalid_cost_score, value}}
  end

  defp selected_decomposition_check(episode) do
    value = Map.get(episode, "selected_decomposition")

    if value == @selected_decomposition do
      :ok
    else
      {:error, {:selected_decomposition_mismatch, value}}
    end
  end

  defp observed_transitions_check(episode) do
    value = Map.get(episode, "observed_transitions")

    if is_list(value) and value != [] and Enum.all?(value, &valid_observed_transition?/1) do
      :ok
    else
      {:error, {:invalid_observed_transitions, value}}
    end
  end

  defp valid_observed_transition?(%{"step" => step}) when is_binary(step), do: true
  defp valid_observed_transition?(_), do: false

  defp key_string(key) when is_binary(key), do: key
  defp key_string(key) when is_atom(key), do: Atom.to_string(key)
  defp key_string(key), do: inspect(key)

  # ---------------------------------------------------------------------------
  # verifier plumbing (vendored in-repo: no external checkout, no skip)
  # ---------------------------------------------------------------------------

  defp python_executable do
    if executable = Enum.find_value(["python3.11", "python3"], &System.find_executable/1) do
      {:ok, executable}
    else
      {:error, :verifier_python_not_found}
    end
  end

  # The verifier runs as an OS process behind a port, read against a
  # monotonic deadline: no Task/spawn (the no-local-DO tripwire bans process
  # execution on the surface), and on timeout the OS process is killed so a
  # hung verifier never outlives the call.
  defp validate_timeout(timeout) when is_integer(timeout) and timeout >= 0, do: :ok
  defp validate_timeout(timeout), do: {:error, {:invalid_verifier_timeout, timeout}}

  defp run_verifier(python, episode_path, timeout) do
    port =
      Port.open({:spawn_executable, python}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        :hide,
        args: [verifier_path(), episode_path]
      ])

    deadline = System.monotonic_time(:millisecond) + timeout

    try do
      collect_verifier(port, [], deadline, timeout)
    catch
      # Anything abnormal mid-collection (an exit signal, a raise): never leave
      # the verifier running with nobody to read it.
      kind, reason ->
        kill_verifier(port)
        :erlang.raise(kind, reason, __STACKTRACE__)
    end
  end

  defp collect_verifier(port, acc, deadline, timeout) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {^port, {:data, data}} ->
        collect_verifier(port, [acc | data], deadline, timeout)

      {^port, {:exit_status, status}} ->
        {:ok, {IO.iodata_to_binary(acc), status}}
    after
      remaining ->
        kill_verifier(port)
        {:error, {:verifier_timeout, timeout}}
    end
  end

  defp kill_verifier(port) do
    with {:os_pid, os_pid} <- Port.info(port, :os_pid),
         kill when is_binary(kill) <- System.find_executable("kill") do
      System.cmd(kill, ["-KILL", Integer.to_string(os_pid)], stderr_to_stdout: true)
    end

    close_port(port)
    flush_verifier(port)
  end

  # The killed process may close the port between any check and the close;
  # an already-closed port is the goal state, not an error.
  defp close_port(port) do
    Port.close(port)
  rescue
    ArgumentError -> :ok
  end

  defp flush_verifier(port) do
    receive do
      {^port, _message} -> flush_verifier(port)
    after
      0 -> :ok
    end
  end

  defp report_verifier_result(output, exit_code) do
    case parse_verifier_output(output) do
      {"VALID", _message} when exit_code == 0 -> {:ok, :valid}
      {"VALID", _message} -> {:error, {:verifier_failed, exit_code, output}}
      {code, message} -> {:error, {code, message}}
      :error -> {:error, {:verifier_unparseable, exit_code, output}}
    end
  end

  defp parse_verifier_output(output) do
    case Regex.run(~r/\[([A-Z_]+)\]\s*(.*)/, String.trim(output)) do
      [_, code, message] -> {code, String.trim(message)}
      _ -> :error
    end
  end
end
