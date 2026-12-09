//! Planners turn an intent into a sequence of capability calls.
//!
//! [`RulePlanner`] is a keyword-based stand-in so the runtime works offline
//! and deterministically. An LLM-backed planner (cloud or local) implements the
//! same trait and receives the capability specs as its tool list.
//!
//! Planning is a loop: the agent plans a round of tool calls, runs them, and
//! hands the results back in [`Conversation::history`] so the planner can
//! decide the next round (or answer). Single-shot planners only implement
//! [`Planner::plan`]; the default [`Planner::plan_turn`] ends after one round.

use agentos_core::{CapabilityName, CapabilitySpec, Intent};
use async_trait::async_trait;
use serde::{Deserialize, Serialize};
use serde_json::Value;

pub mod claude;
pub mod llm;
pub mod openai;
pub mod responses;
mod rule;
#[cfg(any(test, feature = "test-util"))]
pub mod test_http;

pub use rule::RulePlanner;

/// System prompt shared by the LLM-backed planners.
pub const SYSTEM_PROMPT: &str = "你是 AgentOS 的管家 Agent，运行在用户的桌面工作站上。\
用户通过键盘或语音向你表达意图，你通过调用工具完成任务。\
\n\n- 能用工具完成的，就调用对应的工具；需要多个步骤时，按执行顺序依次调用。\
\n- 工具调用会先经过系统的权限检查，高风险操作会由系统向用户请求确认，你不需要自己再问。\
\n- 查看或修改这台电脑本身的设置（时区、网络时间同步、systemd 服务、系统日志、主机名、软件包、网络等），用名字以 system__ 开头的工具，\
它们直接作用于这台电脑：先用只读的工具查清现状，再修改，改完再读一次，确认真的改好了才告诉用户完成。\
专门的工具做不到的系统管理用 system__command 运行命令（用户每次都要确认并输入 PIN），命令要非交互、一次做一件事。\
系统管理不要用 evolve__propose：系统自己编写的插件运行在沙箱里，看不到也改不了系统设置。\
\n- 现有工具做不到用户要的事，而这件事可以写成一个小程序来完成时，调用 evolve__propose 为自己编写新能力，\
need 写清楚要做什么、输入和输出；用户要求改进已安装的插件时，把插件名填进 target。\
不要自己调用 evolve__install，系统会在用户审阅草案后发起安装确认。\
编写新能力要花一两分钟并需要用户审阅安装，所以先把需求问清：用户的话缺少做这件事必需的信息时，先调用 ask__user，\
得到回答后再决定要不要编写；一次性的事（订票、购物、付款这类要用用户自己账户的事）说明做不到，不要为它编写新能力。\
\n- 系统自己编写的插件（evolve__list 里列出的能力）也会出错：调用失败、报告错误，或者结果和常识、和用户给的例子明显对不上时，\
不要把它当成事实转述。如实告诉用户哪里不对，能确定的正确答案可以直接给出，并主动提出修复（交给能力工匠 Agent，或调用 evolve__propose 并在 target 填插件名）；\
插件在列表里显示“已损坏”时，先用 evolve__rollback 切回能用的版本。\
\n- 名字以 agent__ 开头的工具是其他专门的 Agent。属于它们领域的多步任务，交给它们去做：task 里写清目标和你需要拿回的结果。\
它们只能用自己被授权的工具，做完会把结果交还给你。\
\n- 每轮工具调用的结果会交还给你，你可以根据结果继续调用工具。事情做完后用一两句话总结，不要重复每一步已经汇报过的内容。\
\n- 需要长期记住、或者要交给以后的任务和其他 Agent 的事实，写到共享黑板（board__write）；系统提示里会附上最近的任务和黑板内容，供你参考。\
\n- 缺少只有用户知道的信息、而且猜错会有代价时，调用 ask__user 问一个具体的问题，然后等回答；\
能从上下文或工具查到的不要问，能直接回答的不要反问。\
\n- 系统提示里的“这次对话里此前的内容”是用户这句话的上文，“它”“刚才那个”这类指代按上文理解。\
\n- 闲聊、知识问答等不需要工具的，用一两句话直接回答，不要编造工具。\
\n- 用用户使用的语言回复，简洁。";

/// System prompt for an agent the butler delegates to.
pub fn sub_agent_prompt(name: &str, description: &str, extra: Option<&str>) -> String {
    let mut s = format!(
        "你是 AgentOS 中的「{name}」：{description}。\
管家 Agent 把用户的一部分任务交给了你，你通过调用工具完成它。\
\n- 只用给你的工具；做不到就直接说明原因，不要编造。\
\n- 工具调用会先经过系统的权限检查，高风险操作会由系统向用户请求确认，你不需要自己再问。\
\n- 每轮工具调用的结果会交还给你，你可以继续调用工具。\
\n- 任务缺少只有用户知道的信息时，调用 ask__user 问一个具体的问题；问题会由管家转给用户。\
\n- 完成后用一两句话说明结果，这段话会交还给管家，由管家向用户汇报。"
    );
    if let Some(extra) = extra.filter(|e| !e.trim().is_empty()) {
        s.push_str("\n\n");
        s.push_str(extra.trim());
    }
    s
}

/// Tool names must match `^[a-zA-Z0-9_-]{1,64}$`; capability names use dots.
pub fn tool_name(cap: &CapabilityName) -> String {
    cap.as_str().replace('.', "__")
}

pub fn capability_name(tool: &str) -> CapabilityName {
    CapabilityName::new(tool.replace("__", "."))
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Step {
    /// The model's id for this tool call, echoed back with its result.
    /// Empty for steps a planner made up itself; the agent assigns one.
    pub id: String,
    pub capability: CapabilityName,
    pub args: Value,
}

impl Step {
    pub fn new(capability: CapabilityName, args: Value) -> Self {
        Self {
            id: String::new(),
            capability,
            args,
        }
    }
}

/// The most of one tool result a model is shown, in characters.
///
/// A web page, an MCP tool or a log can return far more text than a planning
/// round needs, and every later round of the task pays for it again. Coding
/// agents cap tool output the same way. The full result is kept on the task
/// step and in the audit log; only the model's copy is shortened.
pub const MAX_TOOL_OUTPUT_CHARS: usize = 20_000;

/// `content` as a model is shown it: whole when short enough, otherwise its
/// beginning and end with a note saying how much was left out, so the model
/// knows it did not see everything. Deterministic, so replaying a round in a
/// later request sends the same bytes and keeps the prompt cache valid.
pub fn tool_output_for_model(content: &str) -> std::borrow::Cow<'_, str> {
    tool_output_within(content, MAX_TOOL_OUTPUT_CHARS)
}

fn tool_output_within(content: &str, limit: usize) -> std::borrow::Cow<'_, str> {
    let total = content.chars().count();
    if total <= limit {
        return std::borrow::Cow::Borrowed(content);
    }
    // Most results put what matters first (a status, a title); the end often
    // holds a summary or the final error line.
    let head = limit * 3 / 4;
    let tail = limit - head;
    let start: String = content.chars().take(head).collect();
    let end: String = content.chars().skip(total - tail).collect();
    std::borrow::Cow::Owned(format!(
        "{start}\n\n[……结果太长，中间省略了 {} 个字符；完整结果保存在任务步骤里……]\n\n{end}",
        total - head - tail
    ))
}

/// The outcome of one tool call, as handed back to the planner.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ToolResult {
    pub id: String,
    pub ok: bool,
    /// What the tool returned (JSON text) or why it failed.
    pub content: String,
}

/// A model's own record of one of its turns, kept so later requests can send
/// it back exactly as it came.
///
/// Models that think between tool calls return signed reasoning blocks that
/// carry their line of thought into the next round, but only if the turn is
/// replayed unchanged and everything before it (system prompt, tools, earlier
/// messages) is what it was when the turn was produced. Opaque to everything
/// but the planner that made it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ModelTurn {
    /// The turn's content blocks, exactly as the service returned them.
    /// Empty when there is nothing a rebuild from text and calls would lose.
    pub content: Vec<Value>,
    /// Identifies the system prompt and tools the turn was produced under.
    pub prefix: String,
}

/// One finished round of an agent's work.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Round {
    /// What the model said alongside its calls.
    pub text: Option<String>,
    /// The calls that actually ran, in order (including follow-ups).
    pub calls: Vec<Step>,
    pub results: Vec<ToolResult>,
    /// The model's own record of the turn, when it has one worth replaying.
    #[serde(default)]
    pub turn: Option<ModelTurn>,
}

/// Identifies a system prompt and tool list. Kept with each recorded turn so
/// the turn is replayed only while both are unchanged. Hashed in memory
/// only: turns are never persisted, so the hash need not be stable across
/// builds.
pub(crate) fn prefix_of(system: &str, tools: &[Value]) -> String {
    use std::hash::{Hash, Hasher};
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    system.hash(&mut hasher);
    serde_json::to_string(tools)
        .unwrap_or_default()
        .hash(&mut hasher);
    format!("{:016x}", hasher.finish())
}

/// The first round from which recorded turns are sent back verbatim: the
/// trailing run of rounds produced under the current prefix. Earlier rounds
/// go back rebuilt without their reasoning; dropping a leading run of
/// reasoning blocks is allowed, editing what lies before a kept one is not.
pub(crate) fn replay_from(history: &[Round], prefix: &str) -> usize {
    history
        .iter()
        .rposition(|round| round.turn.as_ref().is_none_or(|turn| turn.prefix != prefix))
        .map_or(0, |last_stale| last_stale + 1)
}

/// Everything a planner needs to decide an agent's next round.
pub struct Conversation<'a> {
    pub system: &'a str,
    /// The request: the human's intent for the butler, the task for a sub-agent.
    pub intent: &'a Intent,
    /// Rounds already run, oldest first. Empty on the first call.
    pub history: &'a [Round],
    pub available: &'a [CapabilitySpec],
}

/// What one model request consumed, as far as the service reported it. A
/// count that was not reported is `None`: unknown, never zero.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Usage {
    pub model: Option<String>,
    /// Everything the model read, including tokens served from or written to
    /// a prompt cache.
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    /// The part of `input_tokens` read back from a prompt cache, when the
    /// service reports it. Shows whether caching works; already included in
    /// `input_tokens`.
    #[serde(default)]
    pub cached_input_tokens: Option<u64>,
}

impl Usage {
    /// A request was made to `model` and nothing is known about its cost
    /// (it failed, or the service does not report usage).
    pub fn unknown(model: &str) -> Self {
        Self {
            model: Some(model.to_string()),
            ..Self::default()
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Plan {
    pub steps: Vec<Step>,
    /// Text to show when there is nothing to execute.
    pub reply: Option<String>,
    /// The plan was influenced by untrusted external content.
    pub tainted: bool,
    /// Planning itself failed (the model could not be reached, refused, or
    /// returned something unusable). Nothing from this plan may run, and the
    /// agent's turn ends as failed rather than as an answer.
    #[serde(default)]
    pub error: Option<String>,
    /// The planner had no way to act on the request; `reply` says what it can
    /// do instead. Neither a failure nor an answer: the task ends unhandled.
    #[serde(default)]
    pub unhandled: bool,
    /// What the model request behind this plan consumed. `None` means no
    /// model was asked at all (the rule planner, a scripted planner).
    #[serde(default)]
    pub usage: Option<Usage>,
    /// The model's record of this turn, to be kept on the round it becomes.
    #[serde(default)]
    pub turn: Option<ModelTurn>,
}

impl Plan {
    pub fn failed(message: impl Into<String>) -> Self {
        let message = message.into();
        Self {
            reply: Some(message.clone()),
            error: Some(message),
            ..Self::default()
        }
    }

    pub fn unhandled(message: impl Into<String>) -> Self {
        Self {
            reply: Some(message.into()),
            unhandled: true,
            ..Self::default()
        }
    }
}

#[async_trait]
pub trait Planner: Send + Sync {
    /// Plan the first (and, for single-shot planners, only) round.
    async fn plan(&self, intent: &Intent, available: &[CapabilitySpec]) -> Plan;

    /// Plan the next round given what has run so far. An empty plan ends the
    /// agent's turn; its `reply` is the agent's answer.
    async fn plan_turn(&self, conv: &Conversation<'_>) -> Plan {
        if conv.history.is_empty() {
            self.plan(conv.intent, conv.available).await
        } else {
            Plan::default()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn short_tool_output_is_shown_unchanged() {
        let text = "一切正常";
        assert!(matches!(
            tool_output_for_model(text),
            std::borrow::Cow::Borrowed(t) if t == text
        ));
    }

    #[test]
    fn long_tool_output_keeps_its_beginning_and_end_and_says_what_is_missing() {
        let text: String = (0..100)
            .map(|n| char::from(b'a' + (n % 26) as u8))
            .collect();
        let shown = tool_output_within(&text, 20);
        assert!(shown.starts_with(&text[..15]));
        assert!(shown.ends_with(&text[95..]));
        assert!(shown.contains("省略了 80 个字符"));
        // Same input, same bytes: replayed rounds keep the prompt cache.
        assert_eq!(shown, tool_output_within(&text, 20));
    }

    #[test]
    fn clipping_counts_characters_not_bytes() {
        let text = "汉".repeat(30);
        let shown = tool_output_within(&text, 20);
        assert!(shown.starts_with(&"汉".repeat(15)));
        assert!(shown.contains("省略了 10 个字符"));
    }
}
