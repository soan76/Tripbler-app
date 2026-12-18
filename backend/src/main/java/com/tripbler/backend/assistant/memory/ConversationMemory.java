package com.tripbler.backend.assistant.memory;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import com.tripbler.backend.assistant.interpret.Interpretation.Intent;
import com.tripbler.backend.assistant.interpret.Interpretation.Slots;

/**
 * 대화의 단기 기억: 대화 기록과 실행 상태. 서버 메모리에만 둔다.
 *
 * <p>턴 처리는 복사본({@link #copy()})을 바꾸고, 그 턴이 아직 유효할 때만 원본을 바꿔 끼운다.
 * 좌표, 도구 결과 원문(영업시간, 주소, 환율 값)은 넣지 않는다. 장소는 ID와 이름만 둔다.
 */
public final class ConversationMemory {

    public static final int MAX_HISTORY_TURNS = 8;
    public static final int MAX_RESULT_SETS = 3;
    public static final int MAX_ISSUED_ACTIONS = 20;

    /** @param assistantText 집사 답변의 요약(템플릿 ID와 안전한 값) 또는 LLM 답변 */
    public record HistoryTurn(String userText, String assistantText) {
    }

    /** 직전 실행. "그럼 5만 엔은?"처럼 앞 요청을 바꿔 다시 할 때 쓴다. 환율 값 자체는 두지 않는다. */
    public record LastAction(Intent intent, Slots slots) {
    }

    public record PlaceItem(String placeId, String name) {
    }

    public record ResultSet(String id, String label, List<PlaceItem> items, boolean superseded) {
        public ResultSet {
            items = List.copyOf(items);
        }

        ResultSet asSuperseded() {
            return new ResultSet(id, label, items, true);
        }
    }

    /** 발급한 실행 지시. status는 issued 또는 앱이 알려 준 최종 상태이며, 끝난 상태는 바뀌지 않는다. */
    public record IssuedAction(String type, String resultSetId, String status) {
    }

    private final Deque<HistoryTurn> history;
    private final Deque<ResultSet> resultSets;
    private final LinkedHashMap<String, IssuedAction> issuedActions;
    private LastAction lastAction;
    private String selectedPlaceId;
    private PendingAction pending;
    private String lastAnswerText;

    public ConversationMemory() {
        this(new ArrayDeque<>(), new ArrayDeque<>(), new LinkedHashMap<>(), null, null, null, null);
    }

    private ConversationMemory(
        Deque<HistoryTurn> history,
        Deque<ResultSet> resultSets,
        LinkedHashMap<String, IssuedAction> issuedActions,
        LastAction lastAction,
        String selectedPlaceId,
        PendingAction pending,
        String lastAnswerText
    ) {
        this.history = history;
        this.resultSets = resultSets;
        this.issuedActions = issuedActions;
        this.lastAction = lastAction;
        this.selectedPlaceId = selectedPlaceId;
        this.pending = pending;
        this.lastAnswerText = lastAnswerText;
    }

    public ConversationMemory copy() {
        return new ConversationMemory(new ArrayDeque<>(history), new ArrayDeque<>(resultSets),
            new LinkedHashMap<>(issuedActions), lastAction, selectedPlaceId, pending, lastAnswerText);
    }

    public List<HistoryTurn> history() {
        return List.copyOf(history);
    }

    public void addHistory(HistoryTurn turn) {
        history.addLast(turn);
        while (history.size() > MAX_HISTORY_TURNS) {
            history.removeFirst();
        }
    }

    /** 최근 결과 목록부터. */
    public List<ResultSet> resultSets() {
        List<ResultSet> recentFirst = new ArrayList<>(resultSets);
        Collections.reverse(recentFirst);
        return recentFirst;
    }

    /** 새 결과 목록. 이전 목록은 대체됨으로 표시하고 최근 3개만 남긴다. */
    public void addResultSet(ResultSet resultSet) {
        List<ResultSet> previous = new ArrayList<>(resultSets);
        resultSets.clear();
        for (ResultSet set : previous) {
            resultSets.addLast(set.asSuperseded());
        }
        resultSets.addLast(resultSet);
        while (resultSets.size() > MAX_RESULT_SETS) {
            resultSets.removeFirst();
        }
    }

    public Optional<ResultSet> resultSet(String id) {
        return resultSets.stream().filter(set -> set.id().equals(id)).findFirst();
    }

    /** 앱이 표시하지 못한 목록(실패·만료·거부·취소)은 사용자가 본 적이 없으므로 참조하지 않게 지운다. */
    public void dropResultSet(String id) {
        resultSets.removeIf(set -> set.id().equals(id));
    }

    /** 장소 ID가 서버가 보관한 결과 목록에 있는지. */
    public boolean knowsPlace(String placeId) {
        return resultSets.stream().anyMatch(set -> set.items().stream().anyMatch(item -> item.placeId().equals(placeId)));
    }

    public void issueAction(String actionId, IssuedAction action) {
        issuedActions.put(actionId, action);
        while (issuedActions.size() > MAX_ISSUED_ACTIONS) {
            String oldest = issuedActions.keySet().iterator().next();
            issuedActions.remove(oldest);
        }
    }

    public Optional<IssuedAction> issuedAction(String actionId) {
        return Optional.ofNullable(issuedActions.get(actionId));
    }

    /** 끝난 상태로 바꾼다. 발급하지 않은 ID거나 이미 끝났으면 아무것도 하지 않는다. */
    public boolean finishAction(String actionId, String status) {
        IssuedAction action = issuedActions.get(actionId);
        if (action == null || !"issued".equals(action.status())) {
            return false;
        }
        issuedActions.put(actionId, new IssuedAction(action.type(), action.resultSetId(), status));
        return true;
    }

    public Map<String, IssuedAction> issuedActions() {
        return Map.copyOf(issuedActions);
    }

    public LastAction lastAction() {
        return lastAction;
    }

    public void setLastAction(LastAction lastAction) {
        this.lastAction = lastAction;
    }

    public String selectedPlaceId() {
        return selectedPlaceId;
    }

    public void setSelectedPlaceId(String selectedPlaceId) {
        this.selectedPlaceId = selectedPlaceId;
    }

    public PendingAction pending() {
        return pending;
    }

    public void setPending(PendingAction pending) {
        this.pending = pending;
    }

    public String lastAnswerText() {
        return lastAnswerText;
    }

    public void setLastAnswerText(String lastAnswerText) {
        this.lastAnswerText = lastAnswerText;
    }
}
