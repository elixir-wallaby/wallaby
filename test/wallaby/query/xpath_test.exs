defmodule Wallaby.XPathTest do
  use ExUnit.Case

  alias Wallaby.Query.XPath

  describe "text/1" do
    test "wraps text containing double quotes in single quotes" do
      assert XPath.text(~s(say "hi")) ==
               ~s{.//*[contains(normalize-space(text()), 'say "hi"')]}
    end

    test "uses concat for text containing both quote types" do
      assert XPath.text(~s(it's "hi")) ==
               ~s{.//*[contains(normalize-space(text()), concat("it's ", '"', "hi", '"', ""))]}
    end
  end

  describe "attribute/2" do
    test "wraps values containing double quotes in single quotes" do
      assert XPath.attribute("value", ~s(a"b)) == ~s{.//*[./@value = 'a"b']}
    end
  end
end
