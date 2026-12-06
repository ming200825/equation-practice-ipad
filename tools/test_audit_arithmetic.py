"""Regression examples for copied fraction bars, division and power precedence."""
from fractions import Fraction
import unittest

from audit_arithmetic import calculate, parts


class ArithmeticCopyTests(unittest.TestCase):
    def test_fraction_division_and_powers(self):
        cases = [
            ('(−1)^(2023)−(27)/(8)×((1)/(3)−1)÷(−3)^(2)', Fraction(-3, 4)),
            ('−5^(2)−[6+(−2)^(2)÷(−2)]', -29),
            ('−1^(2023)+4×(−3)÷(2−4)', 5),
            ('−2^(3)÷(4)/(9)×(−(2)/(3))^(2)−|−2|', -10),
            ('−3^(2)÷(−2)^(2)×1又(1)/(3)×6+(−2)^(3)', -26),
            ('2^(2)÷(4)/(27)×(−(2)/(3))^(3)', -8),
            ('23−(−7)+(−16)', 14),
            ('−1^(4)', -1),
            ('(−1)^(4)', 1),
        ]
        for expression, expected in cases:
            with self.subTest(expression=expression):
                self.assertEqual(calculate(parts('1．计算：' + expression)[0]), expected)

    def test_exponents_do_not_become_subquestion_labels(self):
        copied = '17．(1) (−(1)/(4)−(5)/(6)+(8)/(9))÷(−(1)/(6))^(2)；(2) (−2)^(3)×[1−(−3)]−30÷5。'
        self.assertEqual([calculate(p) for p in parts(copied)], [-7, -38])

    def test_unsupported_expressions_still_require_review(self):
        for expression in ['2**10001', '2**(1/2)', 'sum([1,2])']:
            with self.subTest(expression=expression):
                with self.assertRaises(ValueError):
                    calculate(expression)


if __name__ == '__main__':
    unittest.main()
