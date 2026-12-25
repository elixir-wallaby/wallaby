defmodule Wallaby.Query.XPath do
  @moduledoc false
  # credo:disable-for-this-file Credo.Check.Readability.MaxLineLength

  @type query :: String.t()
  @type xpath :: String.t()
  @type name :: query
  @type id :: query
  @type label :: query

  @doc """
  XPath for links

  This xpath is gracious ripped from capybara via
  https://github.com/jnicklas/xpath/blob/master/lib/xpath/html.rb
  """
  def link(lnk) do
    ~s{.//a[./@href][(((./@id = #{literal(lnk)} or contains(normalize-space(string(.)), #{literal(lnk)})) or contains(./@title, #{literal(lnk)})) or .//img[contains(./@alt, #{literal(lnk)})])]}
  end

  @doc """
  Match any clickable buttons
  """
  def button(query) do
    types = "./@type = 'submit' or ./@type = 'reset' or ./@type = 'button' or ./@type = 'image'"

    locator =
      ~s{(((./@id = #{literal(query)} or ./@name = #{literal(query)} or ./@value = #{literal(query)} or ./@alt = #{literal(query)} or ./@title = #{literal(query)} or contains(normalize-space(string(.)), #{literal(query)}))))}

    ~s{.//input[#{types}][#{locator}] | .//button[(not(./@type) or #{types})][#{locator}]}
  end

  @doc """
  Match any radio buttons
  """
  def radio_button(query) do
    ~s{.//input[./@type = 'radio'][(((./@id = #{literal(query)} or ./@name = #{literal(query)}) or ./@placeholder = #{literal(query)}) or ./@id = //label[contains(normalize-space(string(.)), #{literal(query)})]/@for)] | .//label[contains(normalize-space(string(.)), #{literal(query)})]//.//input[./@type = "radio"]}
  end

  @doc """
  Match any `input` or `textarea` that can be filled with text.
  Excludes any inputs with types of `submit`, `image`, `radio`, `checkbox`,
  `hidden`, or `file`.
  """
  def fillable_field(query) when is_binary(query) do
    ~s{.//*[self::input | self::textarea][not(./@type = 'submit' or ./@type = 'image' or ./@type = 'radio' or ./@type = 'checkbox' or ./@type = 'hidden' or ./@type = 'file')][(((./@id = #{literal(query)} or ./@name = #{literal(query)}) or ./@placeholder = #{literal(query)}) or ./@id = //label[contains(normalize-space(string(.)), #{literal(query)})]/@for)] | .//label[contains(normalize-space(string(.)), #{literal(query)})]//.//*[self::input | self::textarea][not(./@type = 'submit' or ./@type = 'image' or ./@type = 'radio' or ./@type = 'checkbox' or ./@type = 'hidden' or ./@type = 'file')]}
  end

  @doc """
  Match any checkboxes
  """
  def checkbox(query) do
    ~s{.//input[./@type = 'checkbox'][(((./@id = #{literal(query)} or ./@name = #{literal(query)}) or ./@placeholder = #{literal(query)}) or ./@id = //label[contains(normalize-space(string(.)), #{literal(query)})]/@for)] | .//label[contains(normalize-space(string(.)), #{literal(query)})]//.//input[./@type = "checkbox"]}
  end

  @doc """
  Match any `select` by name, id, or label.
  """
  def select(query) do
    ~s{.//select[(((./@id = #{literal(query)} or ./@name = #{literal(query)})) or ./@name = //label[contains(normalize-space(string(.)), #{literal(query)})]/@for or ./@id = //label[contains(normalize-space(string(.)), #{literal(query)})]/@for)] | .//label[contains(normalize-space(string(.)), #{literal(query)})]//.//select}
  end

  @doc """
  Match any `option` by visible text
  """
  def option(query) do
    ~s{.//option[normalize-space(text())=#{literal(query)}]}
  end

  @doc """
  Matches any file field by name, id, or label
  """
  def file_field(query) do
    ~s{.//input[./@type = 'file'][(((./@id = #{literal(query)} or ./@name = #{literal(query)})) or ./@id = //label[contains(normalize-space(string(.)), #{literal(query)})]/@for)] | .//label[contains(normalize-space(string(.)), #{literal(query)})]//.//input[./@type = 'file']}
  end

  @doc """
  Matches any element by its inner text.
  """
  def text(selector) do
    ~s{.//*[contains(normalize-space(text()), #{literal(selector)})]}
  end

  @doc """
  Matches any element by its attribute name and value pair.
  """
  def attribute(name, value) do
    ~s{.//*[./@#{name} = #{literal(value)}]}
  end

  defp literal(value) do
    value = to_string(value)

    cond do
      not String.contains?(value, ~s(")) ->
        ~s("#{value}")

      not String.contains?(value, "'") ->
        "'#{value}'"

      true ->
        parts =
          value
          |> String.split(~s("))
          |> Enum.map_join(~s(, '"', ), &~s("#{&1}"))

        "concat(#{parts})"
    end
  end
end
