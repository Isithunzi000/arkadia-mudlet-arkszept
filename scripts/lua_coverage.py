#!/usr/bin/env python3
"""Instrumentacja i raport pokrycia Lua 5.1 bez zmiany źródeł produktu."""
import argparse
from collections import defaultdict
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

from luaparser import ast
from luaparser.astnodes import Node

ROOT = Path(__file__).resolve().parents[1]
MANIFEST_PATH = ROOT / "docs" / "PRODUKCJA-MP.json"


class CoverageError(Exception):
    pass


def canonical_json(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def required_files(manifest, language=None):
    result = []
    for item in manifest["files"]:
        if not item.get("coverageRequired"):
            continue
        item_language = item.get("language")
        if language == "Lua" and item_language not in (None, "Lua"):
            continue
        if language == "Lua" and item_language is None and not item["path"].endswith(".lua"):
            continue
        result.append(item)
    return sorted(result, key=lambda item: item["path"])


def instrument_source(rel, source, start_id=1):
    """Zwraca instrumentowany tekst, statyczne miejsca i następne wolne ID.

    Wstawki nie zawierają znaków nowego wiersza. Warunki zachowują wartość i
    leniwe liczenie; prawa strona and/or jest nadal wykonywana tylko wtedy,
    gdy wymaga tego oryginalne wyrażenie.
    """
    tree = ast.parse(source)
    edits = defaultdict(list)
    sites = []
    line_sites = {}
    next_id = start_id
    serial = 0
    line_offsets = [0]
    for index, char in enumerate(source):
        if char == "\n":
            line_offsets.append(index + 1)

    def insert(position, order, text):
        nonlocal serial
        serial += 1
        edits[position].append((order, serial, text))

    def add_site(kind, line, outcomes, branch_type=None, logic=None):
        nonlocal next_id
        site = {"id": next_id, "kind": kind, "line": line, "outcomes": outcomes}
        if branch_type:
            site["branchType"] = branch_type
        if logic:
            site["logic"] = logic
        sites.append(site)
        next_id += 1
        return site

    def token_start(node):
        if node is None or node._first_token is None:
            raise CoverageError(f"brak pozycji AST w {rel}")
        return node._first_token.start

    def block_start(block):
        return token_start(block)

    def statement_start(block, index):
        statement = block.body[index]
        if type(statement).__name__ not in ("Call", "Invoke"):
            return token_start(statement)
        if index == 0:
            return token_start(block)
        previous_end = block.body[index - 1]._last_token
        if previous_end is None:
            position = line_offsets[statement._first_token.line - 1]
            while position < len(source) and source[position] in " \t":
                position += 1
            return position
        position = previous_end.stop + 1
        while position < len(source) and (source[position].isspace() or source[position] == ";"):
            position += 1
        return position

    def literal(node):
        if isinstance(node, (int, float)) and not isinstance(node, bool):
            return node
        name = type(node).__name__ if isinstance(node, Node) else None
        if name == "Number":
            return node.n
        if name == "String":
            return node.s
        if name == "UMinusOp":
            value = literal(node.operand)
            return -value if isinstance(value, (int, float)) else None
        return None

    # Wyłącznie proste stałe najwyższego poziomu. Ponowne przypisanie lub
    # przesłonięcie nazwy w jakimkolwiek miejscu wyklucza dowodzenie zakresu.
    assignments = defaultdict(int)
    parameters = defaultdict(int)
    parents = {}

    def scan_assignments(node, parent=None):
        if isinstance(node, list):
            for item in node:
                scan_assignments(item, parent)
            return
        if not isinstance(node, Node):
            return
        parents[id(node)] = parent
        name = type(node).__name__
        targets = []
        if name in ("Assign", "LocalAssign"):
            targets = node.targets
        elif name == "LocalFunction":
            targets = [node.name]
        elif name == "Fornum":
            targets = [node.target]
        elif name == "Forin":
            targets = node.targets
        for target in targets:
            if type(target).__name__ == "Name":
                assignments[target.id] += 1
        if name in ("Function", "LocalFunction", "AnonymousFunction"):
            for argument in node.args:
                if type(argument).__name__ == "Name":
                    parameters[argument.id] += 1
        for key, value in node.__dict__.items():
            if key not in ("_first_token", "_last_token", "comments") and isinstance(value, (list, Node)):
                scan_assignments(value, node)

    scan_assignments(tree)
    constants = {}
    local_returns = defaultdict(list)
    for statement in tree.body.body:
        if type(statement).__name__ != "LocalAssign" or len(statement.targets) != 1:
            continue
        target = statement.targets[0]
        if type(target).__name__ != "Name" or assignments[target.id] != 1:
            continue
        value = literal(statement.values[0]) if len(statement.values) == 1 else None
        if isinstance(value, (int, float, bytes)) and not isinstance(value, bool):
            constants[target.id] = value

    def constant_number(node):
        value = literal(node)
        if isinstance(value, (int, float)) and not isinstance(value, bool):
            return value
        name = type(node).__name__ if isinstance(node, Node) else None
        if name == "Name":
            value = constants.get(node.id)
            return value if isinstance(value, (int, float)) else None
        if name == "ULengthOP":
            value = literal(node.operand)
            if value is None and type(node.operand).__name__ == "Name":
                value = constants.get(node.operand.id)
            return len(value) if isinstance(value, bytes) else None
        return None

    def add_bound(left, right):
        return None if left is None or right is None else left + right

    def sub_bound(left, right):
        return None if left is None or right is None else left - right

    def expression_key(node):
        """Stabilny klucz prostego wyrażenia, niezależny od pozycji AST."""
        if not isinstance(node, Node):
            return None
        name = type(node).__name__
        if name == "Name":
            return "name", node.id
        if name == "Number":
            return "number", node.n
        if name == "String":
            return "string", node.s
        if name == "ULengthOP":
            operand = expression_key(node.operand)
            return ("length", operand) if operand else None
        if name == "Index":
            value = expression_key(node.value)
            index = expression_key(node.idx)
            return ("index", value, index) if value and index else None
        if name in ("AddOp", "SubOp", "MultOp", "DivOp", "ModOp"):
            left = expression_key(node.left)
            right = expression_key(node.right)
            return (name, left, right) if left and right else None
        if name == "Call":
            function = expression_key(node.func)
            arguments = tuple(expression_key(argument) for argument in node.args)
            if function and all(argument is not None for argument in arguments):
                return "call", function, arguments
        return None

    def merge_range(old, new):
        if old is None:
            return new
        lower = old[0] if new[0] is None else new[0] if old[0] is None else max(old[0], new[0])
        upper = old[1] if new[1] is None else new[1] if old[1] is None else min(old[1], new[1])
        return lower, upper

    def add_range(environment, node, bounds):
        key = expression_key(node)
        if key is None:
            return
        bounds = merge_range(environment.get(("range", key)), bounds)
        environment[("range", key)] = bounds
        if type(node).__name__ == "Name":
            environment[node.id] = bounds

    def depends_on(key, name):
        return (isinstance(key, tuple)
                and (key == ("name", name)
                     or any(depends_on(part, name) for part in key
                            if isinstance(part, tuple))))

    def node_uses_name(node, name):
        if isinstance(node, list):
            return any(node_uses_name(item, name) for item in node)
        if not isinstance(node, Node):
            return False
        if type(node).__name__ == "Name":
            return node.id == name
        return any(node_uses_name(value, name)
                   for key, value in node.__dict__.items()
                   if key not in ("_first_token", "_last_token", "comments")
                   and isinstance(value, (list, Node)))

    def set_range(environment, node, bounds):
        key = expression_key(node)
        if type(node).__name__ == "Name":
            for fact in list(environment):
                if (isinstance(fact, tuple)
                        and ((len(fact) == 2 and fact[0] in ("range", "ordered")
                              and depends_on(fact[1], node.id))
                             or (len(fact) == 3
                                 and (depends_on(fact[1], node.id)
                                      or depends_on(fact[2], node.id))))):
                    del environment[fact]
        if key is not None:
            environment[("range", key)] = bounds
        if type(node).__name__ == "Name":
            environment[node.id] = bounds

    def add_relation(environment, relation, left, right):
        left_key, right_key = expression_key(left), expression_key(right)
        if left_key is None or right_key is None:
            return
        environment[(relation, left_key, right_key)] = True
        left_range = number_range(left, environment, left)
        right_range = number_range(right, environment, right)
        if relation == "ge":
            if right_range[0] is not None and right_range[0] == right_range[1]:
                add_range(environment, left, (right_range[0], None))
            if left_range[0] is not None and left_range[0] == left_range[1]:
                add_range(environment, right, (None, left_range[0]))

    def prove_relation(environment, relation, left, right):
        left_key, right_key = expression_key(left), expression_key(right)
        if left_key is None or right_key is None:
            return False
        if left_key == right_key:
            return relation == "ge"
        pending = [(left_key, False)]
        seen = set()
        while pending:
            current, strict = pending.pop()
            state = current, strict
            if state in seen:
                continue
            seen.add(state)
            for key in environment:
                if not isinstance(key, tuple) or len(key) != 3:
                    continue
                edge, source, target = key
                if edge not in ("ge", "gt", "eq"):
                    continue
                directions = [(source, target)]
                if edge == "eq":
                    directions.append((target, source))
                for source, target in directions:
                    if source != current:
                        continue
                    next_strict = strict or edge == "gt"
                    if target == right_key and (relation == "ge" or next_strict):
                        return True
                    pending.append((target, next_strict))
        return False

    def prove_not_greater(environment, left, right):
        """Dowodzi falszu `left > right`, takze gdy left jest NaN.

        Relacja powstaje z wykonanego, falszywego `left > right`. Rownosci
        przenosza ja bez zamiany na `>=`, ktora nie obejmuje przypadku NaN.
        """
        left_key, right_key = expression_key(left), expression_key(right)
        if left_key is None or right_key is None:
            return False
        if left_key == right_key:
            return True
        pending, seen = [left_key], set()
        while pending:
            current = pending.pop()
            if current in seen:
                continue
            seen.add(current)
            for key in environment:
                if not isinstance(key, tuple) or len(key) != 3:
                    continue
                relation, source, target = key
                directions = []
                if relation == "ngt":
                    directions.append((source, target))
                elif relation == "eq":
                    directions.extend(((source, target), (target, source)))
                for source, target in directions:
                    if source != current:
                        continue
                    if target == right_key:
                        return True
                    pending.append(target)
        return False

    def equivalent_range(node, environment):
        key = expression_key(node)
        if key is None:
            return None, None
        result = environment.get(("range", key))
        pending, seen = [key], set()
        while pending:
            current = pending.pop()
            if current in seen:
                continue
            seen.add(current)
            result = merge_range(result, environment.get(("range", current), (None, None)))
            for relation, left, right in [item for item in environment
                                          if isinstance(item, tuple) and len(item) == 3
                                          and item[0] == "eq"]:
                if left == current:
                    pending.append(right)
                elif right == current:
                    pending.append(left)
        return result or (None, None)

    def mark_ordered(environment, node):
        key = expression_key(node)
        if key is not None:
            environment[("ordered", key)] = True
        if type(node).__name__ in ("AddOp", "SubOp", "MultOp", "DivOp", "ModOp"):
            mark_ordered(environment, node.left)
            mark_ordered(environment, node.right)

    def provably_ordered(node, environment):
        name = type(node).__name__
        if name in ("Number", "ULengthOP"):
            return True
        if constant_number(node) is not None:
            return True
        key = expression_key(node)
        if key is not None and environment.get(("ordered", key)):
            return True
        if name in ("AddOp", "SubOp", "MultOp"):
            return (provably_ordered(node.left, environment)
                    and provably_ordered(node.right, environment))
        if name in ("DivOp", "ModOp"):
            return (constant_number(node.right) not in (None, 0)
                    and provably_ordered(node.left, environment)
                    and provably_ordered(node.right, environment))
        if (name == "Call" and type(node.func).__name__ == "Index"
                and type(node.func.value).__name__ == "Name"
                and node.func.value.id == "math"
                and type(node.func.idx).__name__ == "Name"
                and node.func.idx.id in ("floor", "ceil", "min", "max")):
            return bool(node.args) and all(provably_ordered(argument, environment)
                                          for argument in node.args)
        return False

    def add_condition(environment, test, positive):
        name = type(test).__name__
        if name == "AndLoOp" and positive:
            add_condition(environment, test.left, True)
            add_condition(environment, test.right, True)
            return
        if name == "OrLoOp" and not positive:
            add_condition(environment, test.left, False)
            add_condition(environment, test.right, False)
            return
        relations = {
            ("LessThanOp", True): ("gt", True),
            ("LessOrEqThanOp", True): ("ge", True),
            ("GreaterThanOp", True): ("gt", False),
            ("GreaterOrEqThanOp", True): ("ge", False),
            ("EqToOp", True): ("eq", False),
            ("LessThanOp", False): ("ge", False),
            ("LessOrEqThanOp", False): ("gt", False),
            ("GreaterThanOp", False): ("ge", True),
            ("GreaterOrEqThanOp", False): ("gt", True),
            ("NotEqToOp", False): ("eq", False),
        }
        relation = relations.get((name, positive))
        if relation:
            kind, reverse = relation
            left, right = (test.right, test.left) if reverse else (test.left, test.right)
            comparison = name in ("LessThanOp", "LessOrEqThanOp",
                                  "GreaterThanOp", "GreaterOrEqThanOp")
            equality = (name == "EqToOp" and positive) or (name == "NotEqToOp" and not positive)
            if name == "GreaterThanOp" and not positive:
                # Slaba relacja obejmuje zarowno <=, jak i NaN. Nie wolno
                # uzywac jej jako >= przy dowodzeniu niepustosci petli.
                add_relation(environment, "ngt", test.left, test.right)
            if positive and comparison:
                # Prawdziwe porównanie wykonało się i wyklucza NaN.
                mark_ordered(environment, left)
                mark_ordered(environment, right)
            elif comparison and not (provably_ordered(left, environment)
                                     and provably_ordered(right, environment)):
                # Fałszywe porównanie nie rozstrzyga NaN. Nie wolno wtedy
                # wyprowadzać >= ani <= z samego faktu przejścia guardu.
                return
            if equality:
                # NaN nie jest równe sobie, więc osiągalna równość go wyklucza.
                mark_ordered(environment, left)
                mark_ordered(environment, right)
            add_relation(environment, kind, left, right)
        elif name == "EqToOp" and not positive:
            # Długość jest nieujemną liczbą całkowitą; różna od zera jest >= 1.
            for length, other in ((test.left, test.right), (test.right, test.left)):
                if (type(length).__name__ == "ULengthOP"
                        and constant_number(other) == 0):
                    add_range(environment, length, (1, None))

    def block_exits(block):
        if not block.body:
            return False
        last = block.body[-1]
        return (type(last).__name__ == "Return"
                or (type(last).__name__ == "Call"
                    and type(last.func).__name__ == "Name"
                    and last.func.id == "error"))

    def enclosing_length_loop(node, name):
        current = node
        while id(current) in parents:
            current = parents[id(current)]
            if (type(current).__name__ == "Fornum"
                    and type(current.target).__name__ == "Name"
                    and current.target.id == name
                    and type(current.stop).__name__ == "ULengthOP"
                    and type(current.stop.operand).__name__ == "Name"):
                return current.stop.operand.id
        return None

    def number_range(node, environment, location):
        value = constant_number(node)
        if value is not None:
            return value, value
        if not isinstance(node, Node):
            return None, None
        name = type(node).__name__
        known = equivalent_range(node, environment)
        if name == "Name":
            return merge_range(known, environment.get(node.id, (None, None)))
        if name == "ULengthOP":
            return merge_range(known, (0, None))
        if known != (None, None):
            return known
        if name in ("AddOp", "SubOp"):
            left = number_range(node.left, environment, location)
            right = number_range(node.right, environment, location)
            if name == "AddOp":
                return add_bound(left[0], right[0]), add_bound(left[1], right[1])
            if prove_relation(environment, "gt", node.left, node.right):
                return 1, None
            # W ciele `for i = 1, #t` zachodzi i <= #t. To wystarcza
            # do dowodu #t - i >= 0 bez znajomości rozmiaru tabeli.
            if (prove_relation(environment, "ge", node.left, node.right)
                    or (type(node.left).__name__ == "ULengthOP"
                        and type(node.left.operand).__name__ == "Name"
                        and type(node.right).__name__ == "Name"
                        and enclosing_length_loop(location, node.right.id)
                        == node.left.operand.id)):
                return 0, None
            return sub_bound(left[0], right[1]), sub_bound(left[1], right[0])
        if name == "ModOp":
            divisor = constant_number(node.right)
            if divisor is not None and divisor > 0:
                return 0, divisor - 1
            return None, None
        if (name == "Call" and type(node.func).__name__ == "Index"
                and type(node.func.value).__name__ == "Name"
                and node.func.value.id == "math"
                and type(node.func.idx).__name__ == "Name"
                and node.func.idx.id in ("min", "max")):
            arguments = [number_range(argument, environment, location)
                         for argument in node.args]
            if node.func.idx.id == "max":
                known_lowers = [lower for lower, _ in arguments if lower is not None]
                lower = max(known_lowers) if known_lowers else None
            elif not arguments or any(lower is None for lower, _ in arguments):
                lower = None
            else:
                lower = min(lower for lower, _ in arguments)
            upper = None
            if arguments and all(upper is not None for _, upper in arguments):
                upper = (min(upper for _, upper in arguments)
                         if node.func.idx.id == "min"
                         else max(upper for _, upper in arguments))
            return lower, upper
        if name == "Call" and type(node.func).__name__ == "Name":
            candidates = [bounds for position, bounds in local_returns.get(node.func.id, [])
                          if position < token_start(node)]
            if candidates:
                return candidates[-1]
        return None, None

    def exhaustive_assignment(statement, environment):
        """Scala jedno proste przypisanie ze wszystkich dochodzacych sciezek."""
        branches = []
        current = statement
        while type(current).__name__ in ("If", "ElseIf"):
            branches.append(current.body)
            alternative = current.orelse
            if alternative is None:
                return None
            if type(alternative).__name__ == "Block":
                branches.append(alternative)
                break
            current = alternative
        target_node = None
        ranges = []
        for block in branches:
            if block_exits(block):
                continue
            if len(block.body) != 1:
                return None
            assignment = block.body[0]
            if (type(assignment).__name__ not in ("Assign", "LocalAssign")
                    or len(assignment.targets) != 1 or len(assignment.values) != 1
                    or type(assignment.targets[0]).__name__ != "Name"):
                return None
            name = assignment.targets[0].id
            if target_node is not None and name != target_node.id:
                return None
            target_node = assignment.targets[0]
            bounds = number_range(assignment.values[0], environment, assignment)
            if bounds == (None, None):
                return None
            ranges.append(bounds)
        if target_node is None or not ranges:
            return None
        lower = min(item[0] for item in ranges) if all(item[0] is not None for item in ranges) else None
        upper = max(item[1] for item in ranges) if all(item[1] is not None for item in ranges) else None
        return target_node, (lower, upper)

    def ranges_before(node):
        environment = {}
        conditions = []
        chain = []
        current = node
        while id(current) in parents:
            parent = parents[id(current)]
            chain.append((parent, current))
            current = parent
        for parent, child in reversed(chain):
            parent_name = type(parent).__name__
            if parent_name == "Block":
                for statement in parent.body:
                    if statement is child:
                        break
                    statement_name = type(statement).__name__
                    if statement_name in ("Assign", "LocalAssign"):
                        for target in statement.targets:
                            if type(target).__name__ == "Name":
                                conditions = [item for item in conditions
                                              if not node_uses_name(item[0], target.id)]
                        names = [target.id for target in statement.targets
                                 if type(target).__name__ == "Name"]
                        if len(names) != len(statement.targets):
                            continue
                        if len(names) == 1 and len(statement.values) == 1:
                            set_range(environment, statement.targets[0], number_range(
                                statement.values[0], environment, statement))
                        else:
                            for target in statement.targets:
                                set_range(environment, target, (None, None))
                    elif statement_name == "If":
                        merged = exhaustive_assignment(statement, environment)
                        if merged is not None:
                            target_node, bounds = merged
                            set_range(environment, target_node, bounds)
                        if statement.orelse is None and block_exits(statement.body):
                            # Po warunku kończącym blok wykonanie istnieje tylko
                            # wtedy, gdy jego test był fałszywy.
                            add_condition(environment, statement.test, False)
                            conditions.append((statement.test, False))
            elif parent_name in ("If", "While") and child is parent.body:
                add_condition(environment, parent.test, True)
                conditions.append((parent.test, True))
            elif parent_name == "Fornum" and child is parent.body:
                # Wykonanie ciala dowodzi, ze zmienna sterujaca miesci sie
                # miedzy granicami. Krok o nieznanym znaku nie daje zakresu.
                start = number_range(parent.start, environment, parent)
                stop = number_range(parent.stop, environment, parent)
                step = number_range(parent.step, environment, parent) if parent.step else (1, 1)
                if step[0] is not None and step[0] > 0:
                    set_range(environment, parent.target, (start[0], stop[1]))
                elif step[1] is not None and step[1] < 0:
                    set_range(environment, parent.target, (stop[0], start[1]))
        # Równość może wykluczyć NaN dopiero po wcześniejszym porównaniu
        # w tym samym guardzie. Powtarzaj aktywne warunki do punktu stałego.
        for _ in range(len(conditions) + 1):
            before = repr(environment)
            for test, positive in conditions:
                add_condition(environment, test, positive)
            if repr(environment) == before:
                break
        return environment

    def provably_nonempty_fornum(node):
        environment = ranges_before(node)
        start = number_range(node.start, environment, node)
        stop = number_range(node.stop, environment, node)
        step = number_range(node.step, environment, node) if node.step else (1, 1)
        if step[0] is not None and step[0] > 0:
            return (prove_relation(environment, "ge", node.stop, node.start)
                    or (start[1] is not None and stop[0] is not None
                        and start[1] <= stop[0]))
        if step[1] is not None and step[1] < 0:
            return start[0] is not None and stop[1] is not None and start[0] >= stop[1]
        return False

    def provably_nonempty_window(node):
        return provably_bounded_integer_window(node)

    def provably_false_condition(node):
        environment = ranges_before(node)
        return (type(node).__name__ == "GreaterThanOp"
                and (prove_relation(environment, "ge", node.right, node.left)
                     or prove_not_greater(environment, node.left, node.right)))

    def summarize_local_returns(statement):
        name = statement.name.id
        if assignments[name] != 1 or parameters[name]:
            return
        if not statement.body.body or type(statement.body.body[-1]).__name__ != "Return":
            return
        ranges = []
        valid = [True]

        def collect(node, root=False):
            if isinstance(node, list):
                for item in node:
                    collect(item)
                return
            if not isinstance(node, Node):
                return
            node_name = type(node).__name__
            if not root and node_name in ("Function", "LocalFunction", "AnonymousFunction"):
                return
            if node_name == "Return":
                if len(node.values) != 1:
                    valid[0] = False
                    return
                bounds = number_range(node.values[0], ranges_before(node), node)
                if bounds == (None, None):
                    valid[0] = False
                else:
                    ranges.append(bounds)
                return
            for key, value in node.__dict__.items():
                if key not in ("_first_token", "_last_token", "comments") \
                        and isinstance(value, (list, Node)):
                    collect(value)

        collect(statement.body, root=True)
        if not valid[0] or not ranges:
            return
        lower = min(item[0] for item in ranges) if all(item[0] is not None for item in ranges) else None
        upper = max(item[1] for item in ranges) if all(item[1] is not None for item in ranges) else None
        if lower is not None or upper is not None:
            local_returns[name].append((token_start(statement), (lower, upper)))

    for statement in tree.body.body:
        if type(statement).__name__ == "LocalFunction":
            summarize_local_returns(statement)

    def writes_name(node, name):
        if isinstance(node, list):
            return any(writes_name(item, name) for item in node)
        if not isinstance(node, Node):
            return False
        node_name = type(node).__name__
        if node_name == "LocalFunction":
            return type(node.name).__name__ == "Name" and node.name.id == name
        if node_name in ("Function", "AnonymousFunction"):
            return False
        targets = []
        if node_name in ("Assign", "LocalAssign"):
            targets = node.targets
        elif node_name == "Fornum":
            targets = [node.target]
        elif node_name == "Forin":
            targets = node.targets
        for target in targets:
            key = expression_key(target)
            if key is not None and depends_on(key, name):
                return True
        return any(writes_name(value, name)
                   for key, value in node.__dict__.items()
                   if key not in ("_first_token", "_last_token", "comments")
                   and isinstance(value, (list, Node)))

    def loop_assignment(block, name):
        state = {"assigned": False, "shadowed": False}

        def scan(node):
            if isinstance(node, list):
                for item in node:
                    scan(item)
                return
            if not isinstance(node, Node):
                return
            node_name = type(node).__name__
            if node_name in ("Function", "LocalFunction", "AnonymousFunction"):
                if node_name == "LocalFunction" and node.name.id == name:
                    state["shadowed"] = True
                return
            targets = []
            if node_name == "Assign":
                targets = node.targets
                if any(type(target).__name__ == "Name" and target.id == name
                       for target in targets):
                    state["assigned"] = True
            elif node_name in ("LocalAssign", "Forin"):
                targets = node.targets
            elif node_name == "Fornum":
                targets = [node.target]
            if node_name != "Assign" and any(
                    type(target).__name__ == "Name" and target.id == name
                    for target in targets):
                state["shadowed"] = True
            for key, value in node.__dict__.items():
                if key not in ("_first_token", "_last_token", "comments") \
                        and isinstance(value, (list, Node)):
                    scan(value)

        scan(block)
        return state["assigned"] and not state["shadowed"]

    def bounded_iterator_factory(call):
        if type(call).__name__ != "Call" or type(call.func).__name__ != "Name":
            return False
        name = call.func.id
        if assignments[name] != 1 or parameters[name]:
            return False
        declarations = [statement for statement in tree.body.body
                        if type(statement).__name__ == "LocalFunction"
                        and statement.name.id == name
                        and token_start(statement) < token_start(call)]
        if len(declarations) != 1:
            return False
        declaration = declarations[0]
        if (len(declaration.args) != 3 or len(call.args) != 3
                or any(type(argument).__name__ != "Name" for argument in declaration.args)
                or len(declaration.body.body) != 2):
            return False
        initial, returned = declaration.body.body
        if (type(initial).__name__ != "LocalAssign" or len(initial.targets) != 1
                or len(initial.values) != 1
                or type(initial.targets[0]).__name__ != "Name"
                or type(initial.values[0]).__name__ != "Name"
                or initial.values[0].id not in {argument.id for argument in declaration.args}
                or type(returned).__name__ != "Return" or len(returned.values) != 1
                or type(returned.values[0]).__name__ != "AnonymousFunction"):
            return False
        state = initial.targets[0].id
        start_name = initial.values[0].id
        closure = returned.values[0]
        if not closure.body.body or type(closure.body.body[0]).__name__ != "If":
            return False
        guard = closure.body.body[0]
        test = guard.test
        if (guard.orelse is not None or type(test).__name__ != "GreaterOrEqThanOp"
                or type(test.left).__name__ != "Name" or test.left.id != state
                or type(test.right).__name__ != "Name"
                or test.right.id not in {argument.id for argument in declaration.args}
                or test.right.id == start_name
                or len(guard.body.body) != 1
                or type(guard.body.body[0]).__name__ != "Return"
                or len(guard.body.body[0].values) != 1
                or type(guard.body.body[0].values[0]).__name__ != "Nil"):
            return False
        end_name = test.right.id
        return not writes_name(closure.body, start_name) and not writes_name(closure.body, end_name)

    def key_names(key):
        if not isinstance(key, tuple):
            return set()
        result = {key[1]} if key and key[0] == "name" else set()
        for part in key:
            if isinstance(part, tuple):
                result.update(key_names(part))
        return result

    def direct_assignment_value(statement, name):
        if type(statement).__name__ not in ("Assign", "LocalAssign"):
            return False, None
        for index, target in enumerate(statement.targets):
            if type(target).__name__ == "Name" and target.id == name:
                if len(statement.targets) != len(statement.values):
                    return True, None
                return True, statement.values[index]
        return False, None

    def owner_function(location):
        current = location
        while id(current) in parents:
            current = parents[id(current)]
            if type(current).__name__ in ("Function", "LocalFunction", "AnonymousFunction"):
                return current
        return None

    def scope_write_count(name, location):
        owner = owner_function(location)
        root = owner.body if owner is not None else tree.body
        count = 0

        def scan(current):
            nonlocal count
            if isinstance(current, list):
                for item in current:
                    scan(item)
                return
            if not isinstance(current, Node):
                return
            name_of_node = type(current).__name__
            if name_of_node in ("Function", "LocalFunction", "AnonymousFunction"):
                if name_of_node == "LocalFunction" and type(current.name).__name__ == "Name" \
                        and current.name.id == name:
                    count += 1
                return
            targets = []
            if name_of_node in ("Assign", "LocalAssign"):
                targets = current.targets
            elif name_of_node in ("Fornum", "Forin"):
                targets = [current.target] if name_of_node == "Fornum" else current.targets
            for target in targets:
                if type(target).__name__ == "Name" and target.id == name:
                    count += 1
            for key, value in current.__dict__.items():
                if key not in ("_first_token", "_last_token", "comments") \
                        and isinstance(value, (list, Node)):
                    scan(value)

        scan(root)
        return count

    def stable_value_before(name, location):
        owner = owner_function(location)
        if owner is not None and any(type(argument).__name__ == "Name" and argument.id == name
                                     for argument in owner.args):
            return None
        writes = scope_write_count(name, location)
        if writes == 0:
            # Stala z zakresu otaczajacego jest widoczna tylko wtedy, gdy jej
            # nazwa nie ma zadnego innego zapisu ani parametru w calym pliku.
            if assignments[name] != 1 or parameters[name]:
                return None
        elif writes != 1:
            return None
        current = location
        while id(current) in parents:
            parent = parents[id(current)]
            if type(parent).__name__ == "Block":
                for statement in parent.body:
                    if statement is current:
                        break
                    found, value = direct_assignment_value(statement, name)
                    if found:
                        return value
            current = parent
        return None

    def local_function_before(name, location):
        writes = scope_write_count(name, location)
        if writes == 0:
            if assignments[name] != 1 or parameters[name]:
                return None
        elif writes != 1:
            return None
        current = location
        while id(current) in parents:
            parent = parents[id(current)]
            if type(parent).__name__ == "Block":
                for statement in parent.body:
                    if statement is current:
                        break
                    if (type(statement).__name__ == "LocalFunction"
                            and type(statement.name).__name__ == "Name"
                            and statement.name.id == name):
                        return statement
            current = parent
        return None

    def integer_expression(node, location, seen=None):
        if seen is None:
            seen = set()
        if not isinstance(node, Node):
            return False
        name = type(node).__name__
        if name == "Number":
            value = constant_number(node)
            return value is not None and float(value).is_integer()
        if name == "ULengthOP":
            return True
        if name == "Name":
            owner = owner_function(location)
            marker = "name", node.id, id(owner)
            if marker in seen:
                return False
            value = stable_value_before(node.id, location)
            return value is not None and integer_expression(
                value, location, seen | {marker})
        if name in ("AddOp", "SubOp", "MultOp", "ModOp"):
            return (integer_expression(node.left, location, seen)
                    and integer_expression(node.right, location, seen))
        if name == "UMinusOp":
            return integer_expression(node.operand, location, seen)
        if name != "Call":
            return False

        def math_function(function):
            if (type(function).__name__ == "Index"
                    and type(function.value).__name__ == "Name"
                    and function.value.id == "math"
                    and type(function.idx).__name__ == "Name"):
                return function.idx.id
            return None

        function_name = math_function(node.func)
        if function_name is None and type(node.func).__name__ == "Name":
            alias = stable_value_before(node.func.id, location)
            if alias is not None:
                function_name = math_function(alias)
        if function_name in ("floor", "ceil"):
            return True
        if function_name in ("min", "max"):
            return bool(node.args) and all(integer_expression(argument, location, seen)
                                          for argument in node.args)
        if type(node.func).__name__ == "Name":
            function = local_function_before(node.func.id, location)
            if (function is not None and len(function.body.body) == 1
                    and type(function.body.body[0]).__name__ == "Return"
                    and len(function.body.body[0].values) == 1):
                returned = function.body.body[0].values[0]
                return integer_expression(returned, returned, seen)
        return False

    def provably_bounded_integer_window(node):
        """Dowodzi min(i0+win,n)-1 >= i0 dla calkowitego okna while."""
        if node.step not in (None, 1):
            return False
        if (type(node.start).__name__ != "Name"
                or type(node.stop).__name__ != "SubOp"
                or type(node.stop.left).__name__ != "Name"
                or constant_number(node.stop.right) != 1):
            return False
        start_name, last_name = node.start.id, node.stop.left.id
        block = parents.get(id(node))
        while_loop = parents.get(id(block)) if block is not None else None
        if (type(block).__name__ != "Block" or type(while_loop).__name__ != "While"
                or block is not while_loop.body):
            return False
        test = while_loop.test
        if (type(test).__name__ != "LessThanOp"
                or type(test.left).__name__ != "Name" or test.left.id != start_name
                or type(test.right).__name__ != "Name"):
            return False
        limit_name = test.right.id
        statements = block.body
        index = statement_index(block, node)
        if index is None or index == 0:
            return False
        found, minimum = direct_assignment_value(statements[index - 1], last_name)
        if not found:
            return False
        if (type(minimum).__name__ != "Call"
                or type(minimum.func).__name__ != "Index"
                or type(minimum.func.value).__name__ != "Name"
                or minimum.func.value.id != "math"
                or type(minimum.func.idx).__name__ != "Name"
                or minimum.func.idx.id != "min" or len(minimum.args) != 2):
            return False
        lower, upper = minimum.args
        if (type(lower).__name__ != "AddOp"
                or type(lower.left).__name__ != "Name" or lower.left.id != start_name
                or type(lower.right).__name__ != "Name"
                or type(upper).__name__ != "Name" or upper.id != limit_name):
            return False
        window_name = lower.right.id
        environment = ranges_before(node)
        window_range = number_range(lower.right, environment, node)
        if window_range[0] is None or window_range[0] < 1:
            return False
        if not integer_expression(lower.right, node) or not integer_expression(test.right, node):
            return False

        outer_block = parents.get(id(while_loop))
        if type(outer_block).__name__ != "Block":
            return False
        initial = None
        for statement in outer_block.body:
            if statement is while_loop:
                break
            found, value = direct_assignment_value(statement, start_name)
            if found:
                initial = value
        if initial is None or not integer_expression(initial, initial):
            return False
        updates = []
        for statement in statements[index + 1:]:
            found, value = direct_assignment_value(statement, start_name)
            if found:
                updates.append(value)
        if (len(updates) != 1 or scope_write_count(start_name, node) != 2
                or type(updates[0]).__name__ != "AddOp"
                or type(updates[0].left).__name__ != "Name"
                or updates[0].left.id != start_name
                or type(updates[0].right).__name__ != "Name"
                or updates[0].right.id != window_name):
            return False
        # Poczatkowe i0 oraz win sa calkowite, wiec kazdy kolejny stan
        # i0 = i0 + win rowniez jest calkowity.
        return True

    def provably_repeated_forin(node):
        if len(node.iter) != 1 or not bounded_iterator_factory(node.iter[0]):
            return False
        block = parents.get(id(node))
        if type(block).__name__ != "Block":
            return False
        statements = block.body
        current_index = next(index for index, statement in enumerate(statements)
                             if statement is node)
        if current_index < 2:
            return False
        guard = statements[current_index - 1]
        if (type(guard).__name__ != "If" or guard.orelse is not None
                or not block_exits(guard.body)
                or type(guard.test).__name__ != "LessThanOp"
                or type(guard.test.left).__name__ != "Name"
                or constant_number(guard.test.right) != 0):
            return False
        iterator = expression_key(node.iter[0])
        first_index = None
        for index in range(current_index - 2, -1, -1):
            candidate = statements[index]
            if (type(candidate).__name__ == "Forin" and len(candidate.iter) == 1
                    and expression_key(candidate.iter[0]) == iterator):
                first_index = index
                break
        if first_index is None:
            return False
        first = statements[first_index]
        name = guard.test.left.id
        if not loop_assignment(first.body, name):
            return False
        initial_index, initial_value = None, None
        for index in range(first_index - 1, -1, -1):
            found, value = direct_assignment_value(statements[index], name)
            if found:
                initial_index, initial_value = index, value
                break
        if (initial_index is None or initial_value is None
                or constant_number(initial_value) is None
                or constant_number(initial_value) >= 0):
            return False
        between = statements[initial_index + 1:first_index] + statements[first_index + 1:current_index - 1]
        if any(writes_name(statement, name) for statement in between):
            return False
        stable_names = key_names(iterator)
        changed = [first] + statements[first_index + 1:current_index]
        return not any(writes_name(statement, stable_name)
                       for statement in changed for stable_name in stable_names)

    def contains_call(node):
        if isinstance(node, list):
            return any(contains_call(item) for item in node)
        if not isinstance(node, Node):
            return False
        if type(node).__name__ == "Call":
            return True
        return any(contains_call(value)
                   for key, value in node.__dict__.items()
                   if key not in ("_first_token", "_last_token", "comments")
                   and isinstance(value, (list, Node)))

    def pure_data_table(node):
        """Zwraca tylko statyczny konstruktor bez wywolan i skutkow ubocznych."""
        if type(node).__name__ != "Table":
            return None
        allowed = {"Table", "String", "Number", "True", "False", "Nil"}
        for field in node.fields:
            if type(field.value).__name__ not in allowed:
                return None
            if type(field.value).__name__ == "Table" and pure_data_table(field.value) is None:
                return None
        return node

    def statement_index(block, statement):
        for index, candidate in enumerate(block.body):
            if candidate is statement:
                return index
        return None

    def stable_data_table_before(expression, location):
        """Wczytuje konstruktor tylko z ostatniego prostego przypisania w bloku."""
        direct = pure_data_table(expression)
        if direct is not None:
            return direct
        key = expression_key(expression)
        block = parents.get(id(location))
        if key is None or type(block).__name__ != "Block":
            return None
        current_index = statement_index(block, location)
        if current_index is None:
            return None
        # Dowolne wczesniejsze wywolanie moglo zmienic tabele, metatabele albo
        # samo ipairs. Brak wywolan jest celowo konserwatywnym warunkiem dowodu.
        if any(contains_call(statement) for statement in block.body[:current_index]):
            return None
        assignment_index = None
        assigned_value = None
        for index in range(current_index - 1, -1, -1):
            statement = block.body[index]
            if type(statement).__name__ not in ("Assign", "LocalAssign"):
                continue
            if len(statement.targets) != 1 or len(statement.values) != 1:
                continue
            if expression_key(statement.targets[0]) == key:
                assignment_index = index
                assigned_value = statement.values[0]
                break
        if assignment_index is None:
            return None
        stable_names = key_names(key)
        between = block.body[assignment_index + 1:current_index]
        if any(writes_name(statement, name)
               for statement in between for name in stable_names):
            return None
        return pure_data_table(assigned_value)

    def stable_constructor_before(expression, location):
        """Zwraca niezmieniony konstruktor przypisany przed pętlą.

        Do dowodu niepustosci wystarczy pierwszy element; pozostale pola nie
        musza byc statycznymi danymi. Wywolania i zapisy po przypisaniu nadal
        uniewazniaja dowod, dokladnie jak w stable_data_table_before.
        """
        if type(expression).__name__ == "Table":
            return expression
        key = expression_key(expression)
        block = parents.get(id(location))
        if key is None or type(block).__name__ != "Block":
            return None
        current_index = statement_index(block, location)
        if current_index is None:
            return None
        for index in range(current_index - 1, -1, -1):
            statement = block.body[index]
            if type(statement).__name__ not in ("Assign", "LocalAssign"):
                continue
            if len(statement.targets) != 1 or len(statement.values) != 1:
                continue
            if expression_key(statement.targets[0]) != key:
                continue
            if type(statement.values[0]).__name__ != "Table":
                return None
            names = key_names(key)
            between = block.body[index + 1:current_index]
            if any(contains_call(item) or writes_name(item, name)
                   for item in between for name in names):
                return None
            return statement.values[0]
        return None

    def exhaustive_nonempty_assignment_before(expression, location):
        """Dowodzi niepustej listy przypisanej we wszystkich galeziach."""
        key = expression_key(expression)
        block = parents.get(id(location))
        if key is None or type(block).__name__ != "Block":
            return False
        current_index = statement_index(block, location)
        if current_index is None:
            return False
        for statement in reversed(block.body[:current_index]):
            if type(statement).__name__ != "If":
                if type(statement).__name__ not in ("Assign", "LocalAssign"):
                    continue
                # Zwykle przypisanie obsluguje stable_constructor_before.
                return False
            branches = []
            current = statement
            while type(current).__name__ in ("If", "ElseIf"):
                branches.append(current.body)
                alternative = current.orelse
                if alternative is None:
                    return False
                if type(alternative).__name__ == "Block":
                    branches.append(alternative)
                    break
                current = alternative
            for branch in branches:
                if block_exits(branch):
                    continue
                if len(branch.body) != 1:
                    return False
                assignment = branch.body[0]
                if (type(assignment).__name__ not in ("Assign", "LocalAssign")
                        or len(assignment.targets) != 1
                        or len(assignment.values) != 1
                        or expression_key(assignment.targets[0]) != key
                        or type(assignment.values[0]).__name__ != "Table"
                        or not constructor_has_first_item(assignment.values[0])):
                    return False
            return True
        return False

    def constructor_has_first_item(table):
        positional = [field for field in table.fields if field.key is None]
        if not positional:
            return False
        # W konstruktorze bezposrednim pierwszy element musi byc wartoscia,
        # ktora po pomyslnym wykonaniu nie moze byc nil. W szczegolnosci false
        # jest poprawnym, niepustym elementem ipairs, natomiast wynik wywolania
        # moze byc nil i nie daje takiego dowodu.
        return type(positional[0].value).__name__ in {
            "String", "Number", "True", "False", "TrueExpr", "FalseExpr",
            "Table", "AnonymousFunction", "Concat",
        }

    def ipairs_argument(node):
        if assignments["ipairs"] or parameters["ipairs"]:
            return None
        if len(node.iter) != 1:
            return None
        call = node.iter[0]
        if (type(call).__name__ != "Call" or type(call.func).__name__ != "Name"
                or call.func.id != "ipairs" or len(call.args) != 1):
            return None
        return call.args[0]

    def enclosing_ipairs_element_field(expression, location):
        """Dowodzi niepustosci pola kazdego elementu znanego ipairs."""
        if (type(expression).__name__ != "Index"
                or type(expression.value).__name__ != "Name"
                or type(expression.idx).__name__ != "Name"):
            return False
        element_name = expression.value.id
        field_name = expression.idx.id
        current = location
        outer = None
        while id(current) in parents:
            current = parents[id(current)]
            if type(current).__name__ in ("Function", "LocalFunction", "AnonymousFunction"):
                return False
            if (type(current).__name__ == "Forin" and len(current.targets) >= 2
                    and type(current.targets[1]).__name__ == "Name"
                    and current.targets[1].id == element_name):
                outer = current
                break
        if outer is None:
            return False
        source = ipairs_argument(outer)
        if source is None:
            return False
        table = stable_data_table_before(source, outer)
        if table is None or not constructor_has_first_item(table):
            return False
        block = parents.get(id(location))
        current_index = statement_index(block, location) if type(block).__name__ == "Block" else None
        if current_index is None:
            return False
        before = block.body[:current_index]
        if any(contains_call(statement) or writes_name(statement, element_name)
               for statement in before):
            return False
        positional = [field for field in table.fields if field.key is None]
        for element in positional:
            if type(element.value).__name__ != "Table":
                return False
            matching = [field for field in element.value.fields
                        if type(field.key).__name__ == "Name" and field.key.id == field_name]
            if len(matching) != 1:
                return False
            items = pure_data_table(matching[0].value)
            if items is None or not constructor_has_first_item(items):
                return False
        return True

    def provably_nonempty_ipairs(node):
        argument = ipairs_argument(node)
        if argument is None:
            return False
        if (type(argument).__name__ == "Table"
                and constructor_has_first_item(argument)):
            return True
        table = stable_constructor_before(argument, node)
        if table is not None and constructor_has_first_item(table):
            return True
        if exhaustive_nonempty_assignment_before(argument, node):
            return True
        return (enclosing_ipairs_element_field(argument, node)
                or guarded_nonempty_ipairs(argument, node)
                or nonempty_parameter_from_calls(argument, node)
                or provably_filled_before(argument, node))

    def mentions_name(node, names):
        if isinstance(node, list):
            return any(mentions_name(item, names) for item in node)
        if not isinstance(node, Node):
            return False
        if type(node).__name__ == "Name" and node.id in names:
            return True
        return any(mentions_name(value, names)
                   for key, value in node.__dict__.items()
                   if key not in ("_first_token", "_last_token", "comments")
                   and isinstance(value, (list, Node)))

    def nested_function_mentions(location, names):
        owner = owner_function(location)
        root = owner.body if owner is not None else tree.body

        def scan(node):
            if isinstance(node, list):
                return any(scan(item) for item in node)
            if not isinstance(node, Node):
                return False
            if type(node).__name__ in ("Function", "LocalFunction", "AnonymousFunction"):
                return (token_start(node) < token_start(location)
                        and mentions_name(node, names))
            return any(scan(value)
                       for key, value in node.__dict__.items()
                       if key not in ("_first_token", "_last_token", "comments")
                       and isinstance(value, (list, Node)))

        return scan(root)

    def call_receives_names(node, names):
        if isinstance(node, list):
            return any(call_receives_names(item, names) for item in node)
        if not isinstance(node, Node):
            return False
        if type(node).__name__ == "Call":
            expressions = [node.func] + list(node.args)
            if any(names & key_names(expression_key(expression))
                   for expression in expressions):
                return True
        return any(call_receives_names(value, names)
                   for key, value in node.__dict__.items()
                   if key not in ("_first_token", "_last_token", "comments")
                   and isinstance(value, (list, Node)))

    def preserves_nonempty(statements, key):
        names = key_names(key)
        return not any(writes_name(statement, name) or call_receives_names(statement, names)
                       for statement in statements for name in names)

    def guarded_nonempty_ipairs(expression, location):
        key = expression_key(expression)
        if key is None or nested_function_mentions(location, key_names(key)):
            return False
        block = parents.get(id(location))
        if type(block).__name__ != "Block":
            return False
        current_index = statement_index(block, location)
        if current_index is None:
            return False

        parent = parents.get(id(block))
        if type(parent).__name__ == "If" and parent.body is block:
            test = parent.test
            minimum = None
            if type(test).__name__ == "GreaterThanOp":
                minimum = 0
            elif type(test).__name__ == "GreaterOrEqThanOp":
                minimum = 1
            if (minimum is not None and type(test.left).__name__ == "ULengthOP"
                    and expression_key(test.left.operand) == key
                    and constant_number(test.right) is not None
                    and constant_number(test.right) >= minimum
                    and preserves_nonempty(block.body[:current_index], key)):
                return True

        for index in range(current_index - 1, -1, -1):
            statement = block.body[index]
            if type(statement).__name__ != "If" or statement.orelse is not None:
                continue
            test = statement.test
            if (type(test).__name__ != "EqToOp"
                    or type(test.left).__name__ != "ULengthOP"
                    or expression_key(test.left.operand) != key
                    or constant_number(test.right) != 0
                    or not statement.body.body
                    or type(statement.body.body[-1]).__name__ != "Return"):
                continue
            if preserves_nonempty(block.body[index + 1:current_index], key):
                return True
        return False

    def enclosing_length_guard(expression, location):
        """Sprawdza dodatnia dlugosc listy w bloku otaczajacym wywolanie."""
        key = expression_key(expression)
        block = parents.get(id(location))
        if key is None or type(block).__name__ != "Block":
            return False
        current_index = statement_index(block, location)
        if current_index is None:
            return False
        parent = parents.get(id(block))
        if type(parent).__name__ not in ("If", "ElseIf") or parent.body is not block:
            return False
        tests = []
        pending = [parent.test]
        while pending:
            test = pending.pop()
            if type(test).__name__ == "AndLoOp":
                pending.extend((test.left, test.right))
            else:
                tests.append(test)
        for test in tests:
            minimum = None
            if type(test).__name__ == "GreaterThanOp":
                minimum = 0
            elif type(test).__name__ == "GreaterOrEqThanOp":
                minimum = 1
            if (minimum is not None and type(test.left).__name__ == "ULengthOP"
                    and expression_key(test.left.operand) == key
                    and constant_number(test.right) is not None
                    and constant_number(test.right) >= minimum
                    and preserves_nonempty(block.body[:current_index], key)):
                return True
        return False

    def nonempty_call_argument(expression, location):
        if type(expression).__name__ == "Table" and constructor_has_first_item(expression):
            return True
        table = stable_constructor_before(expression, location)
        if table is not None and constructor_has_first_item(table):
            return True
        return (enclosing_length_guard(expression, location)
                or guarded_nonempty_ipairs(expression, location))

    def nonempty_parameter_from_calls(expression, location):
        """Przenosi dowod #arg > 0 ze wszystkich wywolan funkcji lokalnej."""
        if type(expression).__name__ != "Name":
            return False
        owner = owner_function(location)
        if type(owner).__name__ != "LocalFunction" or type(owner.name).__name__ != "Name":
            return False
        parameter = expression.id
        try:
            position = next(index for index, argument in enumerate(owner.args)
                            if type(argument).__name__ == "Name"
                            and argument.id == parameter)
        except StopIteration:
            return False
        name = owner.name.id
        if assignments[name] != 1:
            return False
        calls = []

        def scan(current):
            if isinstance(current, list):
                for item in current:
                    scan(item)
                return
            if not isinstance(current, Node):
                return
            if (type(current).__name__ == "Call"
                    and type(current.func).__name__ == "Name"
                    and current.func.id == name):
                calls.append(current)
            for key, value in current.__dict__.items():
                if key not in ("_first_token", "_last_token", "comments") \
                        and isinstance(value, (list, Node)):
                    scan(value)

        scan(tree)
        return bool(calls) and all(len(call.args) > position
                                   and nonempty_call_argument(call.args[position], call)
                                   for call in calls)

    def nonnil_appended_value(node, location):
        name = type(node).__name__
        if name in {
                "String", "Number", "True", "False", "TrueExpr", "FalseExpr",
                "Table", "AnonymousFunction", "Concat", "AddOp", "SubOp",
                "MultOp", "DivOp", "ModOp", "ULengthOP", "EqToOp",
                "NotEqToOp", "LessThanOp", "LessOrEqThanOp", "GreaterThanOp",
                "GreaterOrEqThanOp", "ULNotOp"}:
            return True
        if name == "UMinusOp":
            return nonnil_appended_value(node.operand, location)
        bounds = number_range(node, ranges_before(location), location)
        return bounds != (None, None)

    def appends_one(statement, key):
        if type(statement).__name__ not in ("Assign", "LocalAssign"):
            return False
        if len(statement.targets) != 1 or len(statement.values) != 1:
            return False
        target = statement.targets[0]
        if (type(target).__name__ != "Index"
                or expression_key(target.value) != key
                or type(target.idx).__name__ != "AddOp"
                or type(target.idx.left).__name__ != "ULengthOP"
                or expression_key(target.idx.left.operand) != key
                or constant_number(target.idx.right) != 1):
            return False
        return nonnil_appended_value(statement.values[0], statement)

    def block_guarantees_append(block, key):
        return any(statement_guarantees_append(statement, key)
                   for statement in block.body)

    def statement_guarantees_append(statement, key):
        if appends_one(statement, key):
            return True
        name = type(statement).__name__
        if name == "Forin":
            return (provably_nonempty_ipairs(statement)
                    and block_guarantees_append(statement.body, key))
        if name == "Fornum":
            return ((provably_nonempty_fornum(statement)
                     or provably_nonempty_window(statement))
                    and block_guarantees_append(statement.body, key))
        return False

    def provably_filled_before(expression, location):
        """Dowodzi niepustosci po gwarantowanym zapisie t[#t + 1] = v."""
        key = expression_key(expression)
        owner = owner_function(location)
        root = owner.body if owner is not None else tree.body
        if key is None:
            return False
        child = location
        while id(child) in parents and parents[id(child)] is not root:
            child = parents[id(child)]
        if parents.get(id(child)) is not root:
            return False
        current_index = statement_index(root, child)
        if current_index is None:
            return False
        for index in range(current_index - 1, -1, -1):
            statement = root.body[index]
            if statement_guarantees_append(statement, key) and preserves_nonempty(
                    root.body[index + 1:current_index], key):
                return True
        return False

    def provably_falsy(node):
        name = type(node).__name__
        if name in ("Nil", "FalseExpr"):
            return True
        return name == "AndLoOp" and (provably_falsy(node.left) or provably_falsy(node.right))

    named_functions = defaultdict(list)
    named_calls = defaultdict(list)

    def collect_functions_and_calls(node):
        if isinstance(node, list):
            for item in node:
                collect_functions_and_calls(item)
            return
        if not isinstance(node, Node):
            return
        name = type(node).__name__
        if (name in ("Function", "LocalFunction")
                and type(node.name).__name__ == "Name"):
            named_functions[node.name.id].append(node)
        if name == "Call" and type(node.func).__name__ == "Name":
            named_calls[node.func.id].append(node)
        for key, value in node.__dict__.items():
            if key not in ("_first_token", "_last_token", "comments") \
                    and isinstance(value, (list, Node)):
                collect_functions_and_calls(value)

    collect_functions_and_calls(tree)

    def function_escapes(name, declaration):
        """Wykrywa alias, eksport lub przekazanie funkcji jako wartosci."""
        allowed = {id(declaration.name)}
        allowed.update(id(call.func) for call in named_calls.get(name, []))
        escaped = [False]

        def scan(node):
            if isinstance(node, list):
                for item in node:
                    scan(item)
                return
            if not isinstance(node, Node):
                return
            if type(node).__name__ == "Name" and node.id == name and id(node) not in allowed:
                escaped[0] = True
                return
            for key, value in node.__dict__.items():
                if key not in ("_first_token", "_last_token", "comments") \
                        and isinstance(value, (list, Node)):
                    scan(value)

        scan(tree)
        return escaped[0]

    escaping_functions = {
        name for name, declarations in named_functions.items()
        if len(declarations) == 1 and function_escapes(name, declarations[0])
    }

    def simple_truthy(node, known_returns):
        name = type(node).__name__
        if name in ("String", "Number", "True", "TrueExpr", "Table",
                    "AnonymousFunction", "Concat"):
            return True
        if name == "OrLoOp":
            return (simple_truthy(node.left, known_returns)
                    or simple_truthy(node.right, known_returns))
        if name == "AndLoOp":
            return (simple_truthy(node.left, known_returns)
                    and simple_truthy(node.right, known_returns))
        return (name == "Call" and type(node.func).__name__ == "Name"
                and node.func.id in known_returns)

    truthy_return_functions = set()
    for _ in range(len(named_functions) + 1):
        changed = False
        for name, declarations in named_functions.items():
            if name in truthy_return_functions or len(declarations) != 1:
                continue
            body = declarations[0].body.body
            if (len(body) == 1 and type(body[0]).__name__ == "Return"
                    and len(body[0].values) == 1
                    and simple_truthy(body[0].values[0], truthy_return_functions)):
                truthy_return_functions.add(name)
                changed = True
        if not changed:
            break

    def known_truthy_call(node):
        if type(node).__name__ != "Call":
            return False
        if type(node.func).__name__ == "Name":
            return node.func.id in truthy_return_functions or node.func.id == "tostring"
        key = expression_key(node.func)
        known = {
            ("index", ("name", "os"), ("name", "time")),
            ("index", ("name", "string"), ("name", "format")),
            ("index", ("name", "string"), ("name", "gsub")),
            ("index", ("name", "string"), ("name", "sub")),
            ("index", ("name", "math"), ("name", "max")),
            ("index", ("name", "math"), ("name", "min")),
            ("index", ("name", "math"), ("name", "floor")),
            ("index", ("name", "math"), ("name", "ceil")),
        }
        return key in known

    def truthy_expr(node, facts):
        if simple_truthy(node, truthy_return_functions) or known_truthy_call(node):
            return True
        key = expression_key(node)
        if key is not None and key in facts:
            return True
        name = type(node).__name__
        if name == "NotEqToOp":
            if type(node.left).__name__ == "Nil":
                return truthy_expr(node.right, facts)
            if type(node.right).__name__ == "Nil":
                return truthy_expr(node.left, facts)
        return False

    def function_scope_facts(owner):
        local_names = {argument.id for argument in owner.args
                       if type(argument).__name__ == "Name"}
        external_keys = set()

        def scan(node):
            if isinstance(node, list):
                for item in node:
                    scan(item)
                return
            if not isinstance(node, Node):
                return
            name = type(node).__name__
            if name in ("Function", "LocalFunction", "AnonymousFunction"):
                if name == "LocalFunction" and type(node.name).__name__ == "Name":
                    local_names.add(node.name.id)
                return
            targets = []
            if name in ("Assign", "LocalAssign"):
                targets = node.targets
            elif name == "Fornum":
                targets = [node.target]
            elif name == "Forin":
                targets = node.targets
            for target in targets:
                if type(target).__name__ == "Name":
                    local_names.add(target.id)
            if name == "Index":
                key = expression_key(node)
                if key is not None:
                    external_keys.add(key)
            for key, value in node.__dict__.items():
                if key not in ("_first_token", "_last_token", "comments") \
                        and isinstance(value, (list, Node)):
                    scan(value)

        scan(owner.body)
        return local_names, {
            key for key in external_keys
            if key_names(key) and not (key_names(key) & local_names)
        }

    scope_facts = {}
    for declarations in named_functions.values():
        for declaration in declarations:
            scope_facts[id(declaration)] = function_scope_facts(declaration)

    entry_truthy = defaultdict(set)
    flow_cache = {}

    def flow_truthy_before(location):
        cached = flow_cache.get(id(location))
        # id() bywa recyklingowane po zwolnieniu wezla AST; trzymamy
        # referencje i sprawdzamy tozsamosc obiektu, zanim uzyjemy fakty.
        if cached is not None and cached[0] is location:
            return cached[1]
        owner = owner_function(location)
        facts = set(entry_truthy.get(id(owner), ()))
        aliases = {}

        def add_fact(key):
            pending = [key]
            while pending:
                current = pending.pop()
                if current is None or current in facts:
                    continue
                facts.add(current)
                if current in aliases:
                    pending.append(aliases[current])

        def clear_name(name):
            pending = [name]
            visited = set()
            while pending:
                current = pending.pop()
                if current in visited:
                    continue
                visited.add(current)
                for fact in list(facts):
                    if depends_on(fact, current):
                        facts.discard(fact)
                for target in list(aliases):
                    source = aliases[target]
                    if depends_on(target, current) or depends_on(source, current):
                        del aliases[target]
                        facts.discard(target)
                        if target[0] == "name":
                            pending.append(target[1])

        def invalidate_nested_writes(statement):
            names = set()
            for key in list(facts) + list(aliases) + list(aliases.values()):
                names.update(key_names(key))
            for name in names:
                if writes_name(statement, name):
                    clear_name(name)

        def assign(statement):
            targets = statement.targets
            values = statement.values
            for target in targets:
                if type(target).__name__ == "Name":
                    clear_name(target.id)
                else:
                    facts.discard(expression_key(target))
            if len(targets) == len(values):
                for target, value in zip(targets, values):
                    key = expression_key(target)
                    if key is None:
                        continue
                    if truthy_expr(value, facts):
                        add_fact(key)
                    source_key = expression_key(value)
                    if (type(target).__name__ == "Name" and source_key is not None
                            and type(value).__name__ in ("Name", "Index")):
                        aliases[key] = source_key

        def condition(test, positive):
            name = type(test).__name__
            if name == "AndLoOp" and positive:
                condition(test.left, True)
                condition(test.right, True)
                return
            if name == "OrLoOp" and not positive:
                condition(test.left, False)
                condition(test.right, False)
                return
            if name == "ULNotOp":
                key = expression_key(test.operand)
                if positive:
                    facts.discard(key)
                else:
                    add_fact(key)
                return
            key = expression_key(test)
            if key is None:
                return
            if positive:
                add_fact(key)
            else:
                facts.discard(key)

        chain = []
        current = location
        while id(current) in parents:
            parent = parents[id(current)]
            chain.append((parent, current))
            current = parent
        started = owner is None
        for parent, child in reversed(chain):
            if not started:
                if parent is not owner.body:
                    continue
                # Inicjalizacja modulu wykonuje sie przed wywolaniem funkcji.
                # Nie wolno nadpisywac faktow wejsciowych instrukcjami spoza
                # biezacej funkcji; zaczynamy od jej wlasnego bloku.
                started = True
            name = type(parent).__name__
            if name == "Block":
                for statement in parent.body:
                    if statement is child:
                        break
                    statement_name = type(statement).__name__
                    if statement_name in ("Assign", "LocalAssign"):
                        assign(statement)
                    elif statement_name == "If" and statement.orelse is None \
                            and block_exits(statement.body):
                        condition(statement.test, False)
                    else:
                        # Petla lub rozgalezienie moglo wykonac zapis przed
                        # biezacym miejscem. Zachowujemy tylko fakty i aliasy
                        # niezalezne od wszystkich nazw zapisanych w instrukcji.
                        invalidate_nested_writes(statement)
            elif name in ("If", "ElseIf", "While") and child is parent.body:
                condition(parent.test, True)
        flow_cache[id(location)] = (location, facts)
        return facts

    def normalized_truthy_before(node, location):
        key = expression_key(node)
        if key is None:
            return False
        current = location
        while id(current) in parents:
            parent = parents[id(current)]
            if type(parent).__name__ == "If" and parent.body is current:
                condition_key = expression_key(parent.test)
                block = parents.get(id(parent))
                if condition_key is not None and type(block).__name__ == "Block":
                    current_index = statement_index(block, parent)
                    for index in range(current_index - 1, -1, -1):
                        candidate = block.body[index]
                        if type(candidate).__name__ != "If":
                            continue
                        test = candidate.test
                        alternative = candidate.orelse
                        if (type(test).__name__ != "AndLoOp"
                                or expression_key(test.left) != condition_key
                                or type(test.right).__name__ != "ULNotOp"
                                or expression_key(test.right.operand) != key
                                or len(candidate.body.body) != 1
                                or type(alternative).__name__ != "ElseIf"
                                or type(alternative.test).__name__ != "ULNotOp"
                                or expression_key(alternative.test.operand) != condition_key
                                or alternative.orelse is not None
                                or len(alternative.body.body) != 1):
                            continue
                        first = candidate.body.body[0]
                        second = alternative.body.body[0]
                        if (type(first).__name__ not in ("Assign", "LocalAssign")
                                or len(first.targets) != 1 or len(first.values) != 1
                                or expression_key(first.targets[0]) != key
                                or not truthy_expr(first.values[0], flow_truthy_before(first))
                                or type(second).__name__ not in ("Assign", "LocalAssign")
                                or len(second.targets) != 1 or len(second.values) != 1
                                or expression_key(second.targets[0]) != key
                                or type(second.values[0]).__name__ != "Nil"):
                            continue
                        names = key_names(key)
                        between = block.body[index + 1:current_index]
                        if not any(writes_name(statement, name)
                                   or call_receives_names(statement, names)
                                   for statement in between for name in names):
                            return True
            current = parent
        return False

    def provably_truthy_at(node, location):
        return (truthy_expr(node, flow_truthy_before(location))
                or normalized_truthy_before(node, location)
                or tracked_pairs_truthy(node, location))

    def tracked_pairs_truthy(node, location):
        """Dowodzi rejestr[k] dla kluczy zbioru utworzonego z rejestrem."""
        if (type(node).__name__ != "Index"
                or type(node.value).__name__ != "Name"
                or type(node.idx).__name__ != "Name"):
            return False
        registry_key = expression_key(node.value)
        key_name = node.idx.id
        current = location
        outer = None
        while id(current) in parents:
            current = parents[id(current)]
            if type(current).__name__ in ("Function", "LocalFunction", "AnonymousFunction"):
                return False
            if (type(current).__name__ == "Forin"
                    and len(current.targets) == 1
                    and type(current.targets[0]).__name__ == "Name"
                    and current.targets[0].id == key_name):
                outer = current
                break
        if outer is None or assignments["pairs"] or parameters["pairs"]:
            return False
        if len(outer.iter) != 1 or type(outer.iter[0]).__name__ != "Call":
            return False
        call = outer.iter[0]
        if (type(call.func).__name__ != "Name" or call.func.id != "pairs"
                or len(call.args) != 1):
            return False
        source = call.args[0]
        if (type(source).__name__ == "OrLoOp"
                and type(source.right).__name__ == "Table"
                and not source.right.fields):
            source = source.left
        source_key = expression_key(source)
        source_root = source.value if type(source).__name__ == "Index" else None
        if source_key is None or type(source_root).__name__ != "Name":
            return False
        source_root_key = expression_key(source_root)
        source_root_name = source_root.id
        registry_name = node.value.id

        def single_assignment(statement):
            if (type(statement).__name__ in ("Assign", "LocalAssign")
                    and len(statement.targets) == 1 and len(statement.values) == 1):
                return statement.targets[0], statement.values[0]
            return None, None

        def empty_reset(statement, name):
            target, value = single_assignment(statement)
            return (type(target).__name__ == "Name" and target.id == name
                    and type(value).__name__ == "Table" and not value.fields)

        def paired_reset(statement, name, other):
            block = parents.get(id(statement))
            if type(block).__name__ != "Block":
                return False
            index = statement_index(block, statement)
            neighbours = []
            if index > 0:
                neighbours.append(block.body[index - 1])
            if index + 1 < len(block.body):
                neighbours.append(block.body[index + 1])
            return any(empty_reset(candidate, other) for candidate in neighbours)

        statements = []

        def scan(current):
            if isinstance(current, list):
                for item in current:
                    scan(item)
                return
            if not isinstance(current, Node):
                return
            if type(current).__name__ in ("Assign", "LocalAssign"):
                statements.append(current)
            for key, value in current.__dict__.items():
                if key not in ("_first_token", "_last_token", "comments") \
                        and isinstance(value, (list, Node)):
                    scan(value)

        scan(tree)
        for statement in statements:
            for target, value in zip(statement.targets, statement.values):
                target_key = expression_key(target)
                names = key_names(target_key)
                if registry_name not in names and source_root_name not in names:
                    continue
                if type(target).__name__ == "Name":
                    if target.id == registry_name:
                        if not empty_reset(statement, registry_name) or not paired_reset(
                                statement, registry_name, source_root_name):
                            return False
                    # Reset calego zbioru kluczy jest bezpieczny: pusty pairs
                    # nie wykonuje ciala, a pozniejsze dodania ponownie wymagaja
                    # prawdziwego wpisu w rejestrze.
                    continue
                if target_key == source_key:
                    if type(value).__name__ == "Table" and not value.fields:
                        continue
                    if (type(value).__name__ == "OrLoOp"
                            and expression_key(value.left) == source_key
                            and type(value.right).__name__ == "Table"
                            and not value.right.fields):
                        continue
                    return False
                if (type(target).__name__ == "Index"
                        and expression_key(target.value) == registry_key):
                    if not simple_truthy(value, truthy_return_functions):
                        return False
                    continue
                if (type(target).__name__ == "Index"
                        and expression_key(target.value) == source_key):
                    if not simple_truthy(value, truthy_return_functions):
                        return False
                    block = parents.get(id(statement))
                    index = statement_index(block, statement) if type(block).__name__ == "Block" else None
                    if index is None:
                        return False
                    found = False
                    for previous_index in range(index - 1, -1, -1):
                        previous = block.body[previous_index]
                        previous_target, previous_value = single_assignment(previous)
                        if (type(previous_target).__name__ == "Index"
                                and expression_key(previous_target.value) == registry_key
                                and expression_key(previous_target.idx) == expression_key(target.idx)
                                and simple_truthy(previous_value, truthy_return_functions)):
                            between = block.body[previous_index + 1:index]
                            if any(writes_name(item, registry_name)
                                   or call_receives_names(item, {registry_name})
                                   for item in between):
                                return False
                            found = True
                            break
                    if not found:
                        return False
                    continue
                return False
        return True

    def provably_falsy_at(node, location):
        if provably_falsy(node):
            return True
        facts = flow_truthy_before(location)
        name = type(node).__name__
        if name == "ULNotOp":
            return provably_truthy_at(node.operand, location)
        if name == "EqToOp":
            if type(node.left).__name__ == "Nil":
                return truthy_expr(node.right, facts)
            if type(node.right).__name__ == "Nil":
                return truthy_expr(node.left, facts)
        return False

    for _ in range(len(named_functions) + 1):
        changed = False
        flow_cache.clear()
        for name, declarations in named_functions.items():
            if len(declarations) != 1:
                continue
            declaration = declarations[0]
            if name in escaping_functions:
                continue
            calls = named_calls.get(name, [])
            if not calls:
                continue
            target_facts = entry_truthy[id(declaration)]
            for position, argument in enumerate(declaration.args):
                if type(argument).__name__ != "Name":
                    continue
                key = expression_key(argument)
                if key not in target_facts and all(
                        len(call.args) > position
                        and provably_truthy_at(call.args[position], call)
                        for call in calls):
                    target_facts.add(key)
                    changed = True
            _, external_keys = scope_facts[id(declaration)]
            for key in external_keys:
                if key not in target_facts and all(
                        key in flow_truthy_before(call) for call in calls):
                    target_facts.add(key)
                    changed = True
        if not changed:
            break
    flow_cache.clear()

    def visit(node, logic_depth=0):
        if node is None:
            return
        if isinstance(node, list):
            for item in node:
                visit(item, logic_depth)
            return
        if not isinstance(node, Node):
            return
        name = type(node).__name__

        if name == "Chunk":
            site = add_site("function", 1, ["hit"])
            insert(0, 10, f'__cov_function({site["id"]});')
            insert(0, 15, "local __cov_line,__cov_cond,__cov_cond_false,__cov_logic_left,__cov_logic_right,"
                          "__cov_for_enter,__cov_for_taken,__cov_for_exit="
                          "__cov_line,__cov_cond,__cov_cond_false,__cov_logic_left,__cov_logic_right,"
                          "__cov_for_enter,__cov_for_taken,__cov_for_exit;")

        if name == "Block":
            for statement_index, statement in enumerate(node.body):
                token = statement._first_token
                if token is None:
                    continue
                line = token.line
                if line not in line_sites:
                    line_sites[line] = add_site("line", line, ["hit"])
                insert(statement_start(node, statement_index), 50,
                       f'__cov_line({line_sites[line]["id"]});')

        if name in ("Function", "LocalFunction", "AnonymousFunction"):
            site = add_site("function", node._first_token.line, ["hit"])
            insert(block_start(node.body), 20, f'__cov_function({site["id"]});')

        if name in ("If", "ElseIf", "While", "Repeat"):
            false_only = name == "If" and (provably_false_condition(node.test)
                                           or provably_falsy_at(node.test, node))
            true_only = ((name == "While" and type(node.test).__name__ == "TrueExpr")
                         or provably_truthy_at(node.test, node))
            outcomes = (["false"] if false_only else ["true"] if true_only
                        else ["true", "false"])
            site = add_site("branch", node._first_token.line, outcomes, "condition")
            helper = ("__cov_cond_false" if false_only else
                      "__cov_cond_true" if true_only else "__cov_cond")
            insert(token_start(node.test), 100, f'{helper}({site["id"]},(')
            insert(node.test._last_token.stop + 1, 1000, '))')

        if name in ("Fornum", "Forin"):
            nonempty = (name == "Fornum" and (provably_nonempty_fornum(node)
                                              or provably_nonempty_window(node))) \
                or (name == "Forin" and (provably_repeated_forin(node)
                                         or provably_nonempty_ipairs(node)))
            outcomes = ["taken"] if nonempty else ["taken", "zero"]
            site = add_site("branch", node._first_token.line, outcomes, "for")
            if nonempty:
                insert(block_start(node.body), 25, f'__cov_line({site["id"]});')
            else:
                insert(node._first_token.start, 30, f'__cov_for_enter({site["id"]});')
                insert(block_start(node.body), 25, f'__cov_for_taken({site["id"]});')
                insert(node._last_token.stop + 1, 70, f' __cov_for_exit({site["id"]})')

        is_logic = name in ("AndLoOp", "OrLoOp")
        if is_logic:
            logic = "and" if name == "AndLoOp" else "or"
            left_truthy = provably_truthy_at(node.left, node)
            left_falsy = provably_falsy_at(node.left, node)
            always_evaluated = ((logic == "or" and left_falsy)
                                or (logic == "and" and left_truthy))
            always_short = logic == "or" and left_truthy
            outcomes = (["evaluated"] if always_evaluated else
                        ["short-circuit"] if always_short else
                        ["short-circuit", "evaluated"])
            site = add_site("branch", node._first_token.line, outcomes, "logic", logic)
            prefix_order = 200 + logic_depth
            suffix_order = 900 - logic_depth
            if always_short:
                insert(token_start(node.left), prefix_order,
                       f'__cov_logic_short_circuit({site["id"]},(')
                insert(node.left._last_token.stop + 1, suffix_order, '))')
            else:
                if not always_evaluated:
                    insert(token_start(node.left), prefix_order,
                           f'__cov_logic_left({site["id"]},{"true" if logic == "and" else "false"},(')
                    insert(node.left._last_token.stop + 1, suffix_order, '))')
                helper = "__cov_logic_evaluated" if always_evaluated else "__cov_logic_right"
                insert(token_start(node.right), prefix_order, f'{helper}({site["id"]},(')
                insert(node.right._last_token.stop + 1, suffix_order, '))')

        child_depth = logic_depth + 1 if is_logic else logic_depth
        for key, value in node.__dict__.items():
            if key in ("_first_token", "_last_token", "comments"):
                continue
            if isinstance(value, (list, Node)):
                visit(value, child_depth)

    visit(tree)
    output = source
    for position in sorted(edits, reverse=True):
        text = "".join(item[2] for item in sorted(edits[position]))
        output = output[:position] + text + output[position:]
    record = {
        "path": rel,
        "sha256": hashlib.sha256(source.encode("utf-8")).hexdigest(),
        "sites": sorted(sites, key=lambda site: site["id"]),
    }
    return output, record, next_id


def collect_static(root, manifest, instrumented_root=None):
    records = []
    next_id = 1
    for item in required_files(manifest, "Lua"):
        rel = item["path"]
        source = (root / rel).read_text()
        actual_hash = hashlib.sha256((root / rel).read_bytes()).hexdigest()
        if actual_hash != item["sha256"]:
            raise CoverageError(f"zmieniony plik bez aktualizacji manifestu: {rel}")
        output, record, next_id = instrument_source(rel, source, next_id)
        if record["sha256"] != item["sha256"]:
            raise CoverageError(f"różne znaczenie tekstu i bajtów: {rel}")
        records.append(record)
        if instrumented_root:
            target = instrumented_root / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(output)
    return {"schemaVersion": 1, "language": "Lua", "files": records}


def static_index(static, manifest=None):
    if static.get("schemaVersion") != 1 or static.get("language") != "Lua":
        raise CoverageError("nieprawidłowy nagłówek statycznego pomiaru Lua")
    files = static.get("files")
    if not isinstance(files, list):
        raise CoverageError("brak plików statycznego pomiaru")
    paths = [item.get("path") for item in files]
    if len(paths) != len(set(paths)):
        raise CoverageError("zduplikowany plik statycznego pomiaru")
    if manifest is not None:
        expected = [item["path"] for item in required_files(manifest, "Lua")]
        if sorted(paths) != expected:
            raise CoverageError("statyczny pomiar nie odpowiada manifestowi")
        by_path = {item["path"]: item for item in required_files(manifest, "Lua")}
        for record in files:
            if record.get("sha256") != by_path[record["path"]]["sha256"]:
                raise CoverageError(f"SHA-256 nie odpowiada manifestowi: {record['path']}")
    index = {}
    for record in files:
        if not isinstance(record.get("sites"), list) or not record["sites"]:
            raise CoverageError(f"brak miejsc pomiaru: {record.get('path')}")
        for site in record["sites"]:
            site_id = site.get("id")
            if not isinstance(site_id, int) or isinstance(site_id, bool) or site_id <= 0:
                raise CoverageError("nieprawidłowy identyfikator pomiaru")
            if site_id in index:
                raise CoverageError(f"zduplikowany identyfikator pomiaru: {site_id}")
            if site.get("kind") not in ("line", "function", "branch"):
                raise CoverageError(f"nieznany rodzaj pomiaru: {site.get('kind')}")
            outcomes = site.get("outcomes")
            expected_count = (1 if site["kind"] in ("line", "function")
                              or outcomes in (["taken"], ["true"], ["false"],
                                              ["evaluated"], ["short-circuit"]) else 2)
            if not isinstance(outcomes, list) or len(outcomes) != expected_count:
                raise CoverageError(f"nieprawidłowe wyniki miejsca: {site_id}")
            index[site_id] = (record, site)
    return index


def normalize_hits(hits, index):
    normalized = {}
    for raw_id, counts in hits.items():
        try:
            site_id = int(raw_id)
        except (TypeError, ValueError):
            raise CoverageError(f"nieprawidłowy licznik: {raw_id}")
        if str(site_id) != str(raw_id) or site_id not in index:
            raise CoverageError(f"nieznany licznik: {raw_id}")
        outcomes = index[site_id][1]["outcomes"]
        if not isinstance(counts, list) or len(counts) != len(outcomes):
            raise CoverageError(f"nieprawidłowa długość licznika: {raw_id}")
        for count in counts:
            if not isinstance(count, int) or isinstance(count, bool) or count < 0:
                raise CoverageError(f"nieprawidłowa wartość licznika: {raw_id}")
        normalized[str(site_id)] = list(counts)
    for site_id in index:
        normalized.setdefault(str(site_id), [0] * len(index[site_id][1]["outcomes"]))
    return {key: normalized[key] for key in sorted(normalized, key=int)}


def metric(sites, hits, kind):
    selected = [site for site in sites if site["kind"] == kind]
    missing = []
    covered = 0
    if kind == "branch":
        total = sum(len(site["outcomes"]) for site in selected)
        for site in selected:
            counts = hits[str(site["id"])]
            for index, outcome in enumerate(site["outcomes"]):
                if counts[index] > 0:
                    covered += 1
                else:
                    missing.append({"id": site["id"], "line": site["line"], "outcome": outcome})
    else:
        total = len(selected)
        for site in selected:
            if hits[str(site["id"])][0] > 0:
                covered += 1
            else:
                missing.append({"id": site["id"], "line": site["line"], "outcome": "hit"})
    percent = 100 if total == 0 else round(covered * 100 / total, 2)
    return {"covered": covered, "total": total, "percent": percent, "missing": missing}


def build_report(manifest, static, hits):
    index = static_index(static, manifest)
    normalized = normalize_hits(hits, index)
    files = []
    for record in sorted(static["files"], key=lambda item: item["path"]):
        metrics = {metric_name: metric(record["sites"], normalized, site_kind)
                   for metric_name, site_kind in
                   (("lines", "line"), ("functions", "function"), ("branches", "branch"))}
        files.append({"path": record["path"], "sha256": record["sha256"], "metrics": metrics})
    summary = {}
    for kind in ("lines", "functions", "branches"):
        covered = sum(item["metrics"][kind]["covered"] for item in files)
        total = sum(item["metrics"][kind]["total"] for item in files)
        summary[kind] = {"covered": covered, "total": total,
                         "percent": 100 if total == 0 else round(covered * 100 / total, 2)}
    complete = all(item["metrics"][kind]["covered"] == item["metrics"][kind]["total"]
                   for item in files for kind in ("lines", "functions", "branches"))
    return {
        "schemaVersion": 1, "language": "Lua", "files": files,
        "summary": summary, "complete": complete,
        "hits": normalized,
        "hitsSha256": hashlib.sha256(canonical_json(normalized).encode()).hexdigest(),
    }


def validate_report(manifest, static, report, require_complete=True):
    if report.get("schemaVersion") != 1 or report.get("language") != "Lua":
        raise CoverageError("nieprawidłowy nagłówek raportu")
    expected = build_report(manifest, static, report.get("hits", {}))
    for key in ("files", "summary", "complete", "hitsSha256"):
        if report.get(key) != expected[key]:
            raise CoverageError(f"raport nie odpowiada surowym licznikom: {key}")
    if require_complete and not report["complete"]:
        incomplete = [item["path"] for item in report["files"]
                      if any(item["metrics"][kind]["covered"] != item["metrics"][kind]["total"]
                             for kind in ("lines", "functions", "branches"))]
        raise CoverageError("niepełne pokrycie: " + ", ".join(incomplete))


def compact_report(manifest, static, report):
    validate_report(manifest, static, report, require_complete=False)
    return {
        "schemaVersion": 1,
        "language": "Lua",
        "files": report["files"],
        "summary": report["summary"],
        "complete": report["complete"],
        "hitsSha256": report["hitsSha256"],
        "staticSha256": hashlib.sha256(canonical_json(static).encode()).hexdigest(),
    }


def aggregate_hit_files(paths):
    result = {}
    for path in sorted(paths, key=lambda item: str(item)):
        payload = json.loads(Path(path).read_text())
        if payload.get("schemaVersion") != 1 or not isinstance(payload.get("hits"), dict):
            raise CoverageError(f"nieprawidłowy plik liczników: {path}")
        for site_id, counts in payload["hits"].items():
            if site_id not in result:
                result[site_id] = list(counts)
            else:
                if len(result[site_id]) != len(counts):
                    raise CoverageError(f"różne długości licznika: {site_id}")
                result[site_id] = [a + b for a, b in zip(result[site_id], counts)]
    return result


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n")


def prepare(root, manifest, output):
    instrumented = output / "instrumented"
    if instrumented.exists():
        shutil.rmtree(instrumented)
    instrumented.mkdir(parents=True)
    static = collect_static(root, manifest, instrumented)
    write_json(output / "lua-static.json", static)
    return static


def build_native_package(root, manifest, output, work):
    """Buduje roboczy XML z instrumentowanymi modułami dla prawdziwego Mudleta.

    Produkcja pozostaje nietknięta. Zmieniany jest wyłącznie tekst roboczego
    pakietu: runtime znajduje się przed modułami, a wrappery package.preload
    zachowują zwykłą kolejność i sposób ładowania produktu.
    """
    static = prepare(root, manifest, work)
    spec = importlib.util.spec_from_file_location(
        "arkszept_coverage_build_xml", root / "scripts" / "build_xml.py")
    build_xml = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(build_xml)
    document = ET.fromstring(build_xml.render_xml(
        build_xml.read_version(), build_xml.read_build()))
    scripts = {node.findtext("name"): node for node in document.findall(".//Script")}
    runtime = (root / "scripts" / "lua_coverage_runtime.lua").read_text()
    meta = scripts["arkszept_meta"].find("script")
    meta.text = runtime + "\n" + (meta.text or "")
    used = set()
    for record in static["files"]:
        rel = record["path"]
        name = Path(rel).stem
        if "/crypto_lua/" in rel:
            name = "crypto_lua_" + name
        elif "/audio/" in rel:
            name = "audio_" + name
        node = scripts[name].find("script")
        original = (root / rel).read_text()
        instrumented = (work / "instrumented" / rel).read_text()
        if not node.text or original not in node.text:
            raise CoverageError(f"nie można podmienić modułu natywnego: {rel}")
        node.text = node.text.replace(original, instrumented, 1)
        used.add(rel)
    if used != {record["path"] for record in static["files"]}:
        raise CoverageError("pakiet natywny nie obejmuje wszystkich plików Lua")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(ET.tostring(document, encoding="unicode") + "\n")
    return static


def run_suite(root, manifest, output, allow_incomplete):
    output.mkdir(parents=True, exist_ok=True)
    static = prepare(root, manifest, output)
    hits_dir = output / "hits"
    if hits_dir.exists():
        shutil.rmtree(hits_dir)
    hits_dir.mkdir()
    runtime = root / "scripts" / "lua_coverage_runtime.lua"
    env = os.environ.copy()
    env["LUA_INIT"] = "@" + str(runtime)
    env["ARKSZEPT_COVERAGE_ROOT"] = str(root)
    env["ARKSZEPT_COVERAGE_INSTRUMENTED"] = str(output / "instrumented")
    env["ARKSZEPT_COVERAGE_OUT"] = str(hits_dir)
    commands = [["lua5.1", "tests/lua/run.lua"]]
    if (root / "tests" / "node" / "sas_e2e.test.mjs").exists():
        commands.append(["node", "--test", "tests/node/sas_e2e.test.mjs"])
    for command in commands:
        print("+ " + " ".join(command), flush=True)
        subprocess.run(command, cwd=root, env=env, check=True)
    hits = aggregate_hit_files(hits_dir.glob("*.json"))
    report = build_report(manifest, static, hits)
    validate_report(manifest, static, report, require_complete=not allow_incomplete)
    write_json(output / "lua-report.json", report)
    for kind in ("lines", "functions", "branches"):
        value = report["summary"][kind]
        print(f'{kind}: {value["covered"]}/{value["total"]} ({value["percent"]:.2f}%)')
    print(f'plików z pełnym pokryciem: {sum(all(item["metrics"][k]["covered"] == item["metrics"][k]["total"] for k in ("lines", "functions", "branches")) for item in report["files"])}/{len(report["files"])}')
    print("raport: " + str(output / "lua-report.json"))


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    prepare_parser = sub.add_parser("instrument")
    run_parser = sub.add_parser("run")
    run_parser.add_argument("--allow-incomplete", action="store_true")
    native_parser = sub.add_parser("native-package")
    native_parser.add_argument("--output", type=Path, required=True)
    native_parser.add_argument("--work", type=Path, required=True)
    validate_parser = sub.add_parser("validate")
    validate_parser.add_argument("--allow-incomplete", action="store_true")
    for item in (prepare_parser, run_parser, native_parser):
        item.add_argument("--root", type=Path, default=ROOT)
        item.add_argument("--manifest", type=Path, default=MANIFEST_PATH)
    for item in (prepare_parser, run_parser):
        item.add_argument("--output", type=Path, default=ROOT / "build" / "coverage")
    validate_parser.add_argument("--manifest", type=Path, default=MANIFEST_PATH)
    validate_parser.add_argument("--static", type=Path, required=True)
    validate_parser.add_argument("--report", type=Path, required=True)
    compact_parser = sub.add_parser("compact")
    compact_parser.add_argument("--manifest", type=Path, default=MANIFEST_PATH)
    compact_parser.add_argument("--static", type=Path, required=True)
    compact_parser.add_argument("--report", type=Path, required=True)
    compact_parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    manifest = json.loads(args.manifest.read_text())
    try:
        if args.command == "instrument":
            static = prepare(args.root.resolve(), manifest, args.output.resolve())
            print(f"instrumentowano {len(static['files'])} plików")
        elif args.command == "run":
            run_suite(args.root.resolve(), manifest, args.output.resolve(), args.allow_incomplete)
        elif args.command == "native-package":
            static = build_native_package(args.root.resolve(), manifest,
                                          args.output.resolve(), args.work.resolve())
            print(f"pakiet natywny: {args.output} ({len(static['files'])} plików)")
        elif args.command == "compact":
            static = json.loads(args.static.read_text())
            report = json.loads(args.report.read_text())
            compact = compact_report(manifest, static, report)
            write_json(args.output, compact)
            print("zapisano raport bazowy: " + str(args.output))
        else:
            static = json.loads(args.static.read_text())
            report = json.loads(args.report.read_text())
            validate_report(manifest, static, report, not args.allow_incomplete)
            print("raport poprawny" + ("" if report["complete"] else ", ale niepełny"))
    except (CoverageError, subprocess.CalledProcessError) as exc:
        print(f"BŁĄD: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
