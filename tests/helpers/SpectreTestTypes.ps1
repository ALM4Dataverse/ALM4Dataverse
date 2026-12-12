function Add-TestSpectreType {
    <#
    .SYNOPSIS
        Installs the fake Spectre.Console types that setup tests render against.
    .DESCRIPTION
        Setup tests exercise wrapper and prompt contracts, not terminal rendering, so they
        substitute a small Spectre.Console implementation that records output and dequeues
        planned answers. A CLR type cannot be replaced once it is loaded, so every file that
        needs these substitutes installs this complete set. Files used to install smaller,
        different sets, which made the suites depend on execution order: whichever file ran
        first decided which members existed for every later file in the process.
    #>
    [CmdletBinding()]
    param()

    if ('Spectre.Console.AnsiConsole' -as [type]) {
        return
    }
    Add-Type -TypeDefinition @'
namespace Spectre.Console {
    public class Markup : Rendering.IRenderable {
        public string Text;
        public Markup(string text) { Text = text; }
        public override string ToString() { return Text; }
    }
    public class Padding { public Padding(int left, int top, int right, int bottom) {} }
    public class BoxBorder { public static object Rounded = new object(); }
    public class PanelHeader { public string Text; public PanelHeader(string text) { Text = text; } }
    public class Panel : Rendering.IRenderable {
        public object Content, Border, BorderStyle, Padding;
        public PanelHeader Header;
        public bool Expand;
        public Panel(object content) { Content = content; }
        public override string ToString() { return (Header == null ? "" : Header.Text) + " " + Content; }
    }
    public class TableColumn { public string Text; public TableColumn(string text) { Text = text; } }
    public class Table : Rendering.IRenderable {
        public System.Collections.Generic.List<Rendering.IRenderable[]> Rows = new System.Collections.Generic.List<Rendering.IRenderable[]>();
        public System.Collections.Generic.List<TableColumn> Columns = new System.Collections.Generic.List<TableColumn>();
        public void AddColumn(TableColumn column) { Columns.Add(column); }
    }
    public class GridColumn { public bool NoWrap; public int Width; public Padding Padding; }
    public class Grid : Rendering.IRenderable {
        public bool Expand;
        public System.Collections.Generic.List<Rendering.IRenderable[]> Rows = new System.Collections.Generic.List<Rendering.IRenderable[]>();
        public void AddColumn() {}
        public void AddColumn(GridColumn column) {}
        public void AddRow(Rendering.IRenderable[] row) { Rows.Add(row); }
    }
    public class Columns : Rendering.IRenderable {
        public bool Expand;
        public Padding Padding;
        public Rendering.IRenderable[] Items;
        public Columns(Rendering.IRenderable[] items) { Items = items; }
    }
    public interface IAnsiConsoleInput {
        bool IsKeyAvailable();
        System.ConsoleKeyInfo? ReadKey(bool intercept);
        System.Threading.Tasks.Task<System.ConsoleKeyInfo?> ReadKeyAsync(bool intercept, System.Threading.CancellationToken token);
    }
    public interface IAnsiConsole {
        IAnsiConsoleInput Input { get; }
    }
    public class TestAnsiConsoleInput : IAnsiConsoleInput {
        public bool IsKeyAvailable() { return AnsiConsole.Keys.Count > 0; }
        public System.ConsoleKeyInfo? ReadKey(bool intercept) {
            if (AnsiConsole.Keys.Count == 0) {
                return new System.ConsoleKeyInfo('\r', System.ConsoleKey.Enter, false, false, false);
            }
            return AnsiConsole.Keys.Dequeue();
        }
        public System.Threading.Tasks.Task<System.ConsoleKeyInfo?> ReadKeyAsync(bool intercept, System.Threading.CancellationToken token) {
            token.ThrowIfCancellationRequested();
            return System.Threading.Tasks.Task.FromResult(ReadKey(intercept));
        }
    }
    public class TestAnsiConsole : IAnsiConsole {
        private readonly IAnsiConsoleInput _input = new TestAnsiConsoleInput();
        public IAnsiConsoleInput Input { get { return _input; } }
    }
    public class SelectionPromptItem<T> {
        private readonly System.Collections.Generic.List<T> _choices;
        public SelectionPromptItem(System.Collections.Generic.List<T> choices) { _choices = choices; }
        public SelectionPromptItem<T> AddChild(T value) {
            _choices.Add(value);
            return this;
        }
    }
    public class SelectionPrompt<T> {
        public string MoreChoicesText, SearchPlaceholderText;
        public System.Func<T, string> Converter;
        public bool WrapAround, SearchEnabled;
        public int PageSize;
        public Style HighlightStyle;
        public System.Collections.Generic.List<T> Choices = new System.Collections.Generic.List<T>();
        public SelectionPromptItem<T> AddChoice(T value) {
            Choices.Add(value);
            return new SelectionPromptItem<T>(Choices);
        }
        public System.Threading.Tasks.Task<T> ShowAsync(object console, System.Threading.CancellationToken token) {
            token.ThrowIfCancellationRequested();
            ((IAnsiConsole)console).Input.ReadKeyAsync(true, token).GetAwaiter().GetResult();
            return System.Threading.Tasks.Task.FromResult((T)AnsiConsole.Answers.Dequeue());
        }
    }
    public class MultiSelectionItem<T> {
        private readonly T _value;
        private readonly System.Collections.Generic.List<T> _selectedChoices;
        public MultiSelectionItem(T value, System.Collections.Generic.List<T> selectedChoices) {
            _value = value;
            _selectedChoices = selectedChoices;
        }
        public bool IsSelected { get { return _selectedChoices.Contains(_value); } }
        public MultiSelectionItem<T> Select() {
            if (!IsSelected) { _selectedChoices.Add(_value); }
            return this;
        }
    }
    public class MultiSelectionPrompt<T> {
        public string MoreChoicesText, SearchPlaceholderText, InstructionsText;
        public bool Required;
        public int PageSize;
        public Style HighlightStyle;
        public System.Collections.Generic.List<T> Choices = new System.Collections.Generic.List<T>();
        public System.Collections.Generic.List<T> SelectedChoices = new System.Collections.Generic.List<T>();
        public MultiSelectionItem<T> AddChoice(T value) {
            Choices.Add(value);
            return new MultiSelectionItem<T>(value, SelectedChoices);
        }
        public System.Threading.Tasks.Task<T[]> ShowAsync(object console, System.Threading.CancellationToken token) {
            token.ThrowIfCancellationRequested();
            ((IAnsiConsole)console).Input.ReadKeyAsync(true, token).GetAwaiter().GetResult();
            object answer = AnsiConsole.Answers.Dequeue();
            if (answer is System.Collections.Generic.IEnumerable<T>) {
                var selected = new System.Collections.Generic.List<T>((System.Collections.Generic.IEnumerable<T>)answer);
                return System.Threading.Tasks.Task.FromResult(selected.ToArray());
            }
            return System.Threading.Tasks.Task.FromResult(new T[] { (T)answer });
        }
    }
    public class ConfirmationPrompt {
        public string Message;
        public bool DefaultValue;
        public ConfirmationPrompt(string message) { Message = message; }
        public System.Threading.Tasks.Task<bool> ShowAsync(object console, System.Threading.CancellationToken token) {
            token.ThrowIfCancellationRequested();
            ((IAnsiConsole)console).Input.ReadKeyAsync(true, token).GetAwaiter().GetResult();
            return System.Threading.Tasks.Task.FromResult((bool)AnsiConsole.Answers.Dequeue());
        }
    }
    public class TextPrompt<T> {
        public bool IsSecret, AllowEmpty;
        public TextPrompt(string text) {}
        public T Show(object console) {
            ((IAnsiConsole)console).Input.ReadKey(true);
            return (T)AnsiConsole.Answers.Dequeue();
        }
    }
    public class StatusContext {}
    public class Style {
        public string Markup;
        public static Style Parse(string value) { return new Style { Markup = value }; }
        public string ToMarkup() { return Markup; }
    }
    public class StatusDisplay {
        public bool AutoRefresh { get; set; }
        public object SpinnerStyle { get; set; }
        public object Start(string status, System.Func<StatusContext, object> callback) {
            return callback(new StatusContext());
        }
    }
    public static class AnsiConsole {
        private static IAnsiConsole _console = new TestAnsiConsole();
        public static IAnsiConsole Console { get { return _console; } set { _console = value; } }
        public static System.Collections.Generic.Queue<object> Answers = new System.Collections.Generic.Queue<object>();
        public static System.Collections.Generic.Queue<System.ConsoleKeyInfo?> Keys = new System.Collections.Generic.Queue<System.ConsoleKeyInfo?>();
        public static System.Collections.Generic.List<object> Output = new System.Collections.Generic.List<object>();
        public static StatusDisplay Status() { return new StatusDisplay(); }
        public static void MarkupLine(string value) { Output.Add(value); }
        public static void WriteLine() {}
        public static void Write(object value) { Output.Add(value); }
        public static void Markup(string value) { Output.Add(value); }
        public static void Clear() { Output.Clear(); }
        public static bool Confirm(string value, bool defaultValue) {
            Console.Input.ReadKey(true);
            return Answers.Count == 0 ? defaultValue : (bool)Answers.Dequeue();
        }
        public static T Ask<T>(string value, T defaultValue) {
            Console.Input.ReadKey(true);
            return Answers.Count == 0 ? defaultValue : (T)Answers.Dequeue();
        }
    }
}
namespace Spectre.Console.Rendering { public interface IRenderable {} }
'@
}
