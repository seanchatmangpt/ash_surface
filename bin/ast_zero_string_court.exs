# Run via: elixir ~/ash_surface/bin/ast_zero_string_court.exs <target_dir_or_file...>
#          elixir ~/ash_surface/bin/ast_zero_string_court.exs --selfcheck
#
# Rule: flag string / heredoc / charlist / sigil literals (including `<>` chains and
# Enum.join of literals) whose STATIC text contains markup tokens. Interpolation alone
# is allowed; interpolated holes are opaque and never complete a token.
defmodule LaneT.AstZeroStringCourt do
  @banned_sigils [:sigil_H, :sigil_L, :sigil_E]
  @banned_modules [
    [:Plug, :HTML],
    [:Phoenix, :HTML],
    [:Phoenix, :Component],
    [:Ash, :Notifier, :PubSub]
  ]

  @hole <<0>>
  @css_props "color|margin|padding|display|font|font-size|font-family|width|height|background|border|position|top|left|right|bottom|flex|grid|opacity|z-index|overflow|text-align|line-height"
  @markup_checks [
    {"tag_open", ~r{</?(?:(?-i:a|b|i|p)|em|strong|div|span|html|body|head|script|style|ul|ol|li|table|tr|td|th|h[1-6]|img|svg|path|button|input|form|label|section|nav|main|header|footer|meta|link|br|hr|pre|code|template|slot)(?:[\s>/\x00]|$)}i},
    {"tag_upper_single", ~r{</[ABIP]>|<[ABIP]\s+[\w-]+=}},
    {"style_attr", ~r/style\s*=/i},
    {"class_attr", ~r/class\s*=\s*["']/i},
    {"css_block", Regex.compile!("\\{[^}]*\\b(?:#{@css_props})\\s*:", "i")},
    {"px_decl", ~r/px\s*;/i}
  ]

  def main(["--selfcheck"]) do
    selfcheck!()
    IO.puts("STANDING=PASS gate=ast_zero_string_court selfcheck=true")
    System.halt(0)
  end

  def main([]) do
    IO.puts(:stderr, "STANDING=REFUSED no_paths_given")
    System.halt(3)
  end

  def main(paths) do
    selfcheck!()

    files =
      paths
      |> Enum.flat_map(fn p ->
        if File.regular?(p), do: [p], else: Path.wildcard(Path.join(p, "**/*.{ex,exs}"))
      end)
      |> Enum.uniq()

    if files == [] do
      IO.puts(:stderr, "STANDING=REFUSED empty_scan paths=#{Enum.join(paths, ",")}")
      System.halt(3)
    end

    case Enum.flat_map(files, &audit_file/1) do
      [] ->
        IO.puts("STANDING=ALIVE gate=ast_zero_string_court files_scanned=#{length(files)}")
        System.halt(0)

      errs ->
        Enum.each(errs, &IO.puts(:stderr, "REFUSED #{&1}"))
        System.halt(1)
    end
  end

  def audit_source(source_code, file_label) do
    ast = Code.string_to_quoted!(source_code, columns: true) |> strip_docs()
    {_ast, acc} = Macro.prewalk(ast, [], &visit_node(&1, &2, file_label))
    acc |> Enum.reverse() |> Enum.uniq()
  end

  # @moduledoc/@doc/@typedoc are prose, not emitted surface: drop them before the walk.
  defp strip_docs(ast) do
    Macro.prewalk(ast, fn
      {:@, m, [{d, _, _}]} when d in [:moduledoc, :doc, :typedoc] -> {:@, m, [{d, [], [nil]}]}
      n -> n
    end)
  end

  @interp_scopes ["ash_surface/projectors/", "ash_pplan/vsm/", "tai/lib/", "projectors/", "vsm/"]
  defp scoped?(file), do: Enum.any?(@interp_scopes, &String.contains?(file, &1))

  defp interpolated?({:<<>>, _, parts}) when is_list(parts),
    do: Enum.any?(parts, &match?({:"::", _, [{{:., _, [Kernel, :to_string]}, _, _}, _]}, &1))

  defp interpolated?(_), do: false

  defp audit_file(path) do
    path |> File.read!() |> audit_source(path)
  rescue
    e -> ["#{path} unparseable=#{Exception.message(e) |> String.slice(0, 80)}"]
  end

  # Banned template sigils
  defp visit_node({sigil, meta, _} = node, acc, file) when sigil in @banned_sigils do
    {node, ["#{file}:#{meta[:line]} banned_template_sigil=#{sigil}" | acc]}
  end

  # Banned module aliases
  defp visit_node({:__aliases__, meta, segments} = node, acc, file) when is_list(segments) do
    if segments in @banned_modules or List.starts_with?(segments, [:Ash, :Signal]) do
      {node, ["#{file}:#{meta[:line]} banned_module=#{Enum.join(segments, ".")}" | acc]}
    else
      {node, acc}
    end
  end

  defp visit_node({:<<>>, meta, _} = node, acc, file) do
    acc =
      if scoped?(file) and interpolated?(node),
        do: ["#{file}:#{meta[:line]} interpolation_banned" | acc],
        else: acc

    visit_literal(node, acc, file)
  end

  defp visit_node(node, acc, file), do: visit_literal(node, acc, file)

  defp visit_literal(node, acc, file) do
    if literal_node?(node) do
      case markup_hit(static(node)) do
        nil -> {node, acc}
        hit -> {node, ["#{file}#{loc(node)} markup_literal=#{hit}" | acc]}
      end
    else
      {node, acc}
    end
  end

  defp loc({_, meta, _}) when is_list(meta), do: if(meta[:line], do: ":#{meta[:line]}", else: "")
  defp loc(_), do: ""

  defp markup_hit(text) do
    Enum.find_value(@markup_checks, fn {name, re} -> if Regex.match?(re, text), do: name end)
  end

  defp literal_node?(s) when is_binary(s), do: true
  defp literal_node?({:<<>>, _, parts}) when is_list(parts), do: true
  defp literal_node?({:<>, _, [_, _]}), do: true
  defp literal_node?({s, _, [{:<<>>, _, _}, _]}) when is_atom(s), do: sigil?(s)
  defp literal_node?([_ | _] = l), do: Enum.all?(l, &is_integer/1)
  defp literal_node?(node), do: join_args(node) != nil

  defp sigil?(a), do: String.starts_with?(Atom.to_string(a), "sigil_")

  # Static text of a node; dynamic parts become an opaque @hole.
  defp static(s) when is_binary(s), do: s

  defp static({:<<>>, _, parts}) when is_list(parts) do
    Enum.map_join(parts, fn
      p when is_binary(p) -> p
      p when is_integer(p) and p in 0..0x10FFFF -> <<p::utf8>>
      {:"::", _, [p, _]} when is_binary(p) -> p
      {:"::", _, [p, _]} when is_integer(p) and p in 1..0x10FFFF -> <<p::utf8>>
      _ -> @hole
    end)
  end

  defp static({:<>, _, [a, b]}), do: static(a) <> static(b)
  defp static({s, _, [{:<<>>, _, _} = inner, _]}) when is_atom(s), do: if(sigil?(s), do: static(inner), else: @hole)

  defp static([_ | _] = l) do
    if Enum.all?(l, &is_integer/1) do
      try do
        List.to_string(l)
      rescue
        _ -> @hole
      end
    else
      @hole
    end
  end

  defp static(node) do
    case join_args(node) do
      {list, sep} when is_list(list) ->
        sep_text = if sep == nil, do: "", else: static(sep)
        Enum.map_join(list, sep_text, &static/1)

      _ ->
        @hole
    end
  end

  # Enum.join(list [, sep]) or list |> Enum.join([sep]) -> {list, sep | nil}
  defp join_args({{:., _, [{:__aliases__, _, [:Enum]}, :join]}, _, [l]}), do: {l, nil}
  defp join_args({{:., _, [{:__aliases__, _, [:Enum]}, :join]}, _, [l, sep]}), do: {l, sep}

  defp join_args({:|>, _, [l, {{:., _, [{:__aliases__, _, [:Enum]}, :join]}, _, rest}]}) when length(rest) <= 1,
    do: {l, List.first(rest)}

  defp join_args(_), do: nil

  # Anti-vacuity: every positive control must be flagged, every negative control clean.
  defp selfcheck! do
    positives = [
      {"defmodule T do def f, do: \"<html><body></body></html>\" end", "markup_pill"},
      {"defmodule T do def f, do: \"</div>\" end", "close_tag_pill"},
      {"defmodule T do def f, do: \"<di\" <> \"v>\" end", "concat_bypass_pill"},
      {"defmodule T do def f(x), do: \"<di\" <> \"v \" <> x <> \">\" end", "concat_interp_pill"},
      {"defmodule T do def f, do: Enum.join([\"<sp\", \"an>\"]) end", "enum_join_pill"},
      {"defmodule T do def f, do: [\"<sp\", \"an>\"] |> Enum.join() end", "pipe_join_pill"},
      {"defmodule T do def f, do: '<div>' end", "charlist_pill"},
      {"defmodule T do def f, do: ~S(<div>) end", "sigil_literal_pill"},
      {"defmodule T do def f(x), do: \"<em>\#{x}</em>\" end", "interp_with_markup_pill"},
      {"defmodule T do def f, do: \"x style=\\\"a\\\"\" end", "style_attr_pill"},
      {"defmodule T do def f, do: \"<div class='a'>\" end", "class_attr_pill"},
      {"defmodule T do def f, do: \"a { color: red }\" end", "css_block_pill"},
      {"defmodule T do def f, do: \"width: 10px;\" end", "px_pill"},
      {"defmodule T do def f(assigns), do: ~H\"hi\" end", "template_sigil_pill"},
      {"defmodule T do alias Plug.HTML end", "module_pill"},
      {"defmodule T do def f, do: \"<a href=x>\" end", "single_letter_a_pill"},
      {"defmodule T do def f, do: \"<p>\" end", "single_letter_p_pill"},
      {"defmodule T do def f, do: \"</P>\" end", "upper_p_pill"},
      {"defmodule T do def f(x), do: \"<div\#{x}>\" end", "hole_terminator_pill"},
      {"defmodule T do def f, do: <<60, \"div>\">> end", "int_segment_pill"},
      {"defmodule T do def f(x), do: \"urn:\#{x}\" end", "lib/ash_surface/projectors/interp_pill.ex"}
    ]

    negatives = [
      {"defmodule T do def f(x), do: \"val-\#{x}\" end", "interpolation_only_ok"},
      {"defmodule T do def f(x), do: \"a\" <> x <> \"b\" end", "plain_concat_ok"},
      {"defmodule T do def f, do: Enum.join([\"a\", \"b\"], \",\") end", "plain_join_ok"},
      {"defmodule T do def f, do: 'abc' end", "plain_charlist_ok"},
      {"defmodule T do def f(a), do: \"n=\#{a} rest\" end", "interp_text_ok"}
    ]

    Enum.each(positives, fn {code, label} ->
      if audit_source(code, label) == [] do
        IO.puts(:stderr, "STANDING=REFUSED vacuous_gate_missed_positive=#{label}")
        System.halt(2)
      end
    end)

    Enum.each(negatives, fn {code, label} ->
      case audit_source(code, label) do
        [] ->
          :ok

        hits ->
          IO.puts(:stderr, "STANDING=REFUSED false_positive_on_negative=#{label} #{inspect(hits)}")
          System.halt(2)
      end
    end)
  end
end

LaneT.AstZeroStringCourt.main(System.argv())
