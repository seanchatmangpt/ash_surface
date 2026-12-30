defmodule AshSurface.Transport do
  @moduledoc """
  Pure pre-dispatch transport selection.

  Selection is intentionally separate from execution. Once dispatch begins, this
  module never authorizes automatic transport fallback: a timeout or disconnect can
  occur after the server has already executed a consequential action.

  ## Declared dimension facts (v26.9.17 F6, the selection frontier)

  Selection weighs delegated dimension facts — cost class, latency class, and
  privacy class, each `:low | :medium | :high` — carried in the action profile's
  `"transportFacts"` map. `facts_from_profile/1` normalizes the contract profile
  shape for `select/3`'s `:facts` opt. The facts are delegated truth: an absent
  or `nil` fact means "not delegated" and is never defaulted or re-derived.

  When dimensions are declared, the decision exposes the admitted-alternatives
  frontier — every non-dominated available transport, in declared order — and
  selection stays deterministic:

    * an available preference that is non-dominated still wins
      (`:preferred_available`); preference is never a license to pick a
      dominated alternative;
    * otherwise the frontier's best member is selected (`:dimension_weighed`)
      by fixed priority: cost, then latency, then privacy — lower is better for
      cost and latency, higher is better for privacy (stronger guarantee) — and
      a full tie falls to declared order;
    * an axis is comparable only where BOTH alternatives carry a declared
      class; incomparable axes never dominate.

  Absent-fact behavior is typed: with no delegated facts the decision carries
  `dimensions: :undelegated`, every available alternative is trivially
  non-dominated (the frontier mirrors the available set — no silent pruning),
  and the historical preference law decides unchanged.
  """

  alias AshSurface.Telemetry
  alias AshSurface.Vocabulary

  @known_transports Vocabulary.known_transports()

  # Admitted dimension vocabulary (v26.9.17 F6; ontology.ttl surf:SelectionEdge),
  # single-sourced in AshSurface.Vocabulary.
  @dimensions Vocabulary.dimensions()
  @dimension_classes Vocabulary.dimension_classes()
  # Fixed deterministic weighing priority: cost, then latency, then privacy.
  @dimension_priority Vocabulary.dimension_priority()

  defmodule Decision do
    @enforce_keys [:declared, :available, :selected, :preferred, :reason]

    @type dimensions :: :undelegated | :declared

    @type t :: %__MODULE__{
            action_id: String.t() | nil,
            declared: [atom()],
            available: [atom()],
            selected: atom(),
            preferred: atom(),
            reason: atom(),
            dispatch_state: :not_dispatched | :dispatched,
            fallback: :pre_dispatch_only,
            dimensions: dimensions(),
            frontier: [atom()]
          }
    defstruct [
      :action_id,
      :declared,
      :available,
      :selected,
      :preferred,
      :reason,
      dispatch_state: :not_dispatched,
      fallback: :pre_dispatch_only,
      dimensions: :undelegated,
      frontier: []
    ]
  end

  @doc """
  Pure pre-dispatch selection: picks one transport from the `:available` set
  over the `:declared` order and returns `{:ok, %Decision{}}`.

  Options:

    * `:preferred` — the declared preference (default `:http`);
    * `:action_id` — carried verbatim onto the decision;
    * `:facts` — delegated dimension facts (see `facts_from_profile/1`).

  Without delegated facts the historical law decides: an available preference
  wins (`:preferred_available`), otherwise the first declared transport that
  is available (`:preferred_unavailable`). With delegated facts the decision
  is weighed on the declared axes, and a preference only wins when it is
  non-dominated (`:preferred_available`), never a dominated alternative.

  Typed refusals — never silent repairs — for unknown transports, availability
  outside the declared set, an unknown preference, or malformed facts.

  ## Examples

      iex> {:ok, decision} = AshSurface.Transport.select([:http, :phoenix_channel], [:phoenix_channel], preferred: :http, action_id: "Ticket#read")
      iex> {decision.selected, decision.reason, decision.dimensions, decision.action_id}
      {:phoenix_channel, :preferred_unavailable, :undelegated, "Ticket#read"}

      The undelegated frontier mirrors the available set — no silent pruning:

      iex> {:ok, decision} = AshSurface.Transport.select([:http, :phoenix_channel], [:http, :phoenix_channel], preferred: :http)
      iex> {decision.selected, decision.reason, decision.dimensions, decision.frontier}
      {:http, :preferred_available, :undelegated, [:http, :phoenix_channel]}

      Declared facts weigh the decision; preference never picks a dominated
      alternative (`http` strictly better on cost, equal on latency):

      iex> facts = %{http: %{cost: :low, latency: :low}, phoenix_channel: %{cost: :high, latency: :low}}
      iex> {:ok, decision} = AshSurface.Transport.select([:http, :phoenix_channel], [:http, :phoenix_channel], preferred: :phoenix_channel, facts: facts)
      iex> {decision.selected, decision.reason, decision.dimensions, decision.frontier}
      {:http, :dimension_weighed, :declared, [:http]}

      Refusals are typed:

      iex> AshSurface.Transport.select([:http], [:smoke_signal])
      {:error, {:unknown_transport, [:smoke_signal]}}

      iex> AshSurface.Transport.select([:http], [:http, :phoenix_channel])
      {:error, {:unadmitted_transport, [:phoenix_channel]}}

      iex> AshSurface.Transport.select([:http, :http], [:http])
      {:error, {:duplicate_transport, [:http]}}

      iex> AshSurface.Transport.select([:http], [:http], preferred: :carrier_pigeon)
      {:error, {:unknown_transport, :carrier_pigeon}}
  """
  @spec select([atom()], [atom()], keyword()) :: {:ok, Decision.t()} | {:error, term()}
  def select(declared, available, opts \\ []) do
    preferred = Keyword.get(opts, :preferred, :http)
    action_id = Keyword.get(opts, :action_id)
    raw_facts = Keyword.get(opts, :facts, %{})

    with :ok <- validate_transports(declared),
         :ok <- validate_transports(available),
         :ok <- validate_available_subset(declared, available),
         :ok <- validate_preferred(preferred),
         {:ok, facts} <- admit_facts(raw_facts),
         {:ok, selected, reason, dimensions, frontier} <-
           choose(declared, available, preferred, facts) do
      decision = %Decision{
        action_id: action_id,
        declared: declared,
        available: available,
        selected: selected,
        preferred: preferred,
        reason: reason,
        dimensions: dimensions,
        frontier: frontier
      }

      Telemetry.transport_selected(decision)
      {:ok, decision}
    end
  end

  @doc """
  Reads the delegated transport dimension facts out of an action profile map
  (the contract's `surface.actions[].profile` shape: binary keys).

  Returns `{:ok, facts}` — the normalized map for `select/3`'s `:facts` opt.
  An absent or null `"transportFacts"` key is `{:ok, %{}}`: not delegated,
  never defaulted. Malformed shapes and unknown names or classes are typed
  refusals, never silent drops.

  ## Examples

      iex> AshSurface.Transport.facts_from_profile(%{"transportFacts" => %{"http" => %{"cost" => "low", "privacy" => "high"}}})
      {:ok, %{http: %{cost: :low, privacy: :high}}}

      Absent (or null) facts are "not delegated", not empty authority:

      iex> AshSurface.Transport.facts_from_profile(%{})
      {:ok, %{}}

      iex> AshSurface.Transport.facts_from_profile(%{"transportFacts" => nil})
      {:ok, %{}}

      Unknown vocabulary is a typed refusal:

      iex> AshSurface.Transport.facts_from_profile(%{"transportFacts" => %{"http" => %{"cost" => "free"}}})
      {:error, {:unknown_dimension_class, {:http, :cost, "free"}}}

      iex> AshSurface.Transport.facts_from_profile("http")
      {:error, :profile_must_be_a_map}
  """
  @spec facts_from_profile(term()) :: {:ok, map()} | {:error, term()}
  def facts_from_profile(profile) when is_map(profile) do
    raw =
      case Map.fetch(profile, "transportFacts") do
        {:ok, value} ->
          value

        :error ->
          case Map.fetch(profile, :transportFacts) do
            {:ok, value} -> value
            :error -> nil
          end
      end

    case raw do
      nil -> {:ok, %{}}
      facts -> admit_facts(facts)
    end
  end

  def facts_from_profile(_profile), do: {:error, :profile_must_be_a_map}

  @spec mark_dispatched(Decision.t()) :: Decision.t()
  def mark_dispatched(%Decision{} = decision), do: %{decision | dispatch_state: :dispatched}

  @spec fallback_allowed?(Decision.t()) :: boolean()
  def fallback_allowed?(%Decision{dispatch_state: :not_dispatched}), do: true
  def fallback_allowed?(%Decision{}), do: false

  @typedoc "Typed failure classification (twin of the JS runtime's dispatch states/outcomes)."
  @type classification :: %{
          dispatch_state: :not_dispatched | :dispatched,
          failure_outcome: nil | :unknown_after_dispatch,
          fallback_allowed: boolean()
        }

  @doc """
  Classifies a transport failure by phase, per the runtime's law: a failure
  before dispatch is `:not_dispatched` (nothing sent, fallback still open); any
  failure after dispatch (adapter rejection, deadline, abort) is
  `:unknown_after_dispatch` with no cross-transport retry. `cause` is carried
  for call-site clarity and never changes the class. Unknown phases return
  `{:error, :unknown_phase}`.
  """
  @spec classify_failure(:pre_dispatch | :post_dispatch, term()) ::
          classification() | {:error, :unknown_phase}
  def classify_failure(:pre_dispatch, _cause),
    do: %{dispatch_state: :not_dispatched, failure_outcome: nil, fallback_allowed: true}

  def classify_failure(:post_dispatch, _cause),
    do: %{
      dispatch_state: :dispatched,
      failure_outcome: :unknown_after_dispatch,
      fallback_allowed: false
    }

  def classify_failure(_phase, _cause), do: {:error, :unknown_phase}

  # -- selection calculus ----------------------------------------------------

  defp choose(_declared, [], preferred, _facts),
    do: {:error, {:unsupported_transport, %{preferred: preferred, available: []}}}

  defp choose(declared, available, preferred, facts) do
    frontier = frontier(declared, available, facts)

    if dimensions_declared?(facts) do
      cond do
        preferred in available and preferred in frontier ->
          {:ok, preferred, :preferred_available, :declared, frontier}

        true ->
          {:ok, frontier_best(frontier, declared, facts), :dimension_weighed, :declared, frontier}
      end
    else
      cond do
        preferred in available ->
          {:ok, preferred, :preferred_available, :undelegated, frontier}

        true ->
          selected = Enum.find(declared, &(&1 in available))
          {:ok, selected, :preferred_unavailable, :undelegated, frontier}
      end
    end
  end

  # The admitted-alternatives frontier: every available transport (in declared
  # order) that no other available transport dominates on the declared axes.
  defp frontier(declared, available, facts) do
    ordered = Enum.filter(declared, &(&1 in available))

    Enum.reject(ordered, fn transport ->
      Enum.any?(ordered, fn other ->
        other != transport and dominates?(other, transport, facts)
      end)
    end)
  end

  # a dominates b iff a is at least as good on every axis comparable between
  # them (both declared) and strictly better on at least one such axis.
  defp dominates?(a, b, facts) do
    comparisons = Enum.map(@dimension_priority, &compare(&1, a, b, facts))

    Enum.member?(comparisons, :better) and not Enum.member?(comparisons, :worse)
  end

  defp compare(dimension, a, b, facts) do
    case {fact(facts, a, dimension), fact(facts, b, dimension)} do
      {nil, _} -> :incomparable
      {_, nil} -> :incomparable
      {class, class} -> :equal
      {class_a, class_b} -> if better?(dimension, class_a, class_b), do: :better, else: :worse
    end
  end

  defp fact(facts, transport, dimension),
    do: facts |> Map.get(transport, %{}) |> Map.get(dimension)

  # Lower is better for cost and latency; higher is better for privacy.
  defp better?(:privacy, class_a, class_b), do: rank(class_a) > rank(class_b)
  defp better?(_dimension, class_a, class_b), do: rank(class_a) < rank(class_b)

  defp rank(class), do: Enum.find_index(@dimension_classes, &(&1 == class))

  # Deterministic frontier winner: compared pairwise in declared order, the
  # first comparable axis with differing classes decides; a full tie falls to
  # declared order.
  defp frontier_best([head | rest], declared, facts) do
    Enum.reduce(rest, head, fn candidate, champion ->
      if lex_better?(candidate, champion, declared, facts), do: candidate, else: champion
    end)
  end

  defp lex_better?(a, b, declared, facts) do
    winner =
      Enum.find_value(@dimension_priority, fn dimension ->
        case compare(dimension, a, b, facts) do
          :better -> a
          :worse -> b
          _other -> nil
        end
      end)

    (winner || declared_order_winner(a, b, declared)) == a
  end

  defp declared_order_winner(a, b, declared) do
    if Enum.find_index(declared, &(&1 == a)) <= Enum.find_index(declared, &(&1 == b)),
      do: a,
      else: b
  end

  defp dimensions_declared?(facts),
    do: Enum.any?(facts, fn {_transport, dimensions} -> dimensions != %{} end)

  # -- fact admission (delegated facts, fail closed) --------------------------

  # Accepts the atom shape (`%{http: %{cost: :low}}`) and the contract's
  # binary-key shape (`%{"http" => %{"cost" => "low"}}`); `nil`-valued facts
  # are dropped as "not delegated"; anything outside the admitted vocabulary
  # is a typed refusal.
  defp admit_facts(facts) when is_map(facts) and not is_struct(facts) do
    Enum.reduce_while(facts, {:ok, %{}}, fn
      {transport, dimensions}, {:ok, acc} ->
        with {:ok, transport} <- transport_key(transport),
             {:ok, dimensions} <- admit_dimensions(transport, dimensions) do
          {:cont, {:ok, Map.put(acc, transport, dimensions)}}
        else
          {:error, _reason} = error -> {:halt, error}
        end
    end)
  end

  defp admit_facts(_facts), do: {:error, :facts_must_be_a_map}

  defp admit_dimensions(transport, dimensions)
       when is_map(dimensions) and not is_struct(dimensions) do
    Enum.reduce_while(dimensions, {:ok, %{}}, fn {dimension, class}, {:ok, acc} ->
      case dimension_key(transport, dimension) do
        {:ok, _dimension} when is_nil(class) ->
          {:cont, {:ok, acc}}

        {:ok, dimension} ->
          case class_key(transport, dimension, class) do
            {:ok, class} -> {:cont, {:ok, Map.put(acc, dimension, class)}}
            {:error, _reason} = error -> {:halt, error}
          end

        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
  end

  defp admit_dimensions(_transport, _dimensions), do: {:error, :transport_facts_must_be_a_map}

  defp transport_key(transport) when transport in @known_transports, do: {:ok, transport}

  defp transport_key(other) when is_binary(other) do
    case Enum.find(@known_transports, &(Atom.to_string(&1) == other)) do
      nil -> {:error, {:unknown_transport, [other]}}
      transport -> {:ok, transport}
    end
  end

  defp transport_key(other), do: {:error, {:unknown_transport, [other]}}

  defp dimension_key(_transport, dimension) when dimension in @dimensions, do: {:ok, dimension}

  defp dimension_key(transport, other) do
    case is_binary(other) && Enum.find(@dimensions, &(Atom.to_string(&1) == other)) do
      dimension when is_atom(dimension) and dimension not in [nil, false] -> {:ok, dimension}
      _ -> {:error, {:unknown_dimension, {transport, other}}}
    end
  end

  defp class_key(_transport, _dimension, class) when class in @dimension_classes,
    do: {:ok, class}

  defp class_key(transport, dimension, other) do
    case is_binary(other) && Enum.find(@dimension_classes, &(Atom.to_string(&1) == other)) do
      class when is_atom(class) and class not in [nil, false] -> {:ok, class}
      _ -> {:error, {:unknown_dimension_class, {transport, dimension, other}}}
    end
  end

  # -- transport-set fences (unchanged) ---------------------------------------

  defp validate_available_subset(declared, available) do
    unadmitted = available -- declared
    if unadmitted == [], do: :ok, else: {:error, {:unadmitted_transport, unadmitted}}
  end

  defp validate_preferred(preferred) when preferred in @known_transports, do: :ok
  defp validate_preferred(preferred), do: {:error, {:unknown_transport, preferred}}

  # A transport set is a set: a repeated member would put the same transport
  # on the frontier twice and let it "win" a tie-break against itself.
  defp validate_transports(transports) when is_list(transports) do
    unknown = Enum.reject(transports, &(&1 in @known_transports))
    duplicates = transports |> Enum.frequencies() |> Enum.filter(fn {_t, n} -> n > 1 end)

    cond do
      unknown != [] ->
        {:error, {:unknown_transport, unknown}}

      duplicates != [] ->
        {:error, {:duplicate_transport, duplicates |> Enum.map(&elem(&1, 0)) |> Enum.sort()}}

      true ->
        :ok
    end
  end

  defp validate_transports(_), do: {:error, :transports_must_be_a_list}
end
