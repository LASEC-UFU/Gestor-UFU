"""General UI check entry point for the financial workspace.

Focused notes, clipboard, row transfer, dimensions and native-pointer suites
remain separate; this entry verifies the new complete workspace interaction.
"""
from pathlib import Path
import runpy

runpy.run_path(str(Path(__file__).with_name('contas_finance_workspace_ui_check.py')), run_name='__main__')
