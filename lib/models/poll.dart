// ─────────────────────────────────────────────────────────────────
//  Poll models — supports both local data and API (Laravel backend)
// ─────────────────────────────────────────────────────────────────

class PollOption {
  final String id;
  final String text;
  final int votes;

  PollOption({required this.id, required this.text, required this.votes});

  factory PollOption.fromJson(Map<String, dynamic> json) {
    return PollOption(
      id:    json['id'].toString(),
      text:  json['text'] as String,
      votes: json['votes'] as int? ?? 0,
    );
  }

  PollOption copyWith({int? votes}) =>
      PollOption(id: id, text: text, votes: votes ?? this.votes);
}

class PollQuestion {
  final String id;
  final String question;
  final List<PollOption> options;

  PollQuestion({required this.id, required this.question, required this.options});

  int get totalVotes => options.fold(0, (sum, o) => sum + o.votes);

  double getPercentage(String optionId) {
    final option = options.firstWhere(
      (o) => o.id == optionId,
      orElse: () => PollOption(id: '', text: '', votes: 0),
    );
    return totalVotes > 0 ? (option.votes / totalVotes * 100) : 0;
  }
}

class Poll {
  final String id;
  final String region;
  final String title;    // the poll title
  final String question; // the actual question text
  final String type;     // poll or survey
  final String status;   // active or closed
  final List<PollQuestion> questions;
  final int totalVotes;
  final bool hasVoted;
  final String endDate;

  Poll({
    required this.id,
    required this.region,
    required this.title,
    required this.question,
    required this.type,
    required this.status,
    required this.questions,
    required this.totalVotes,
    required this.hasVoted,
    required this.endDate,
  });

  factory Poll.fromJson(Map<String, dynamic> json) {
    final options = (json['options'] as List<dynamic>? ?? [])
        .map((o) => PollOption.fromJson(o as Map<String, dynamic>))
        .toList();

    final questionText = json['question'] as String? ?? '';

    final pollQuestion = PollQuestion(
      id:       json['id'].toString(),
      question: questionText,
      options:  options,
    );

    return Poll(
      id:         json['id'].toString(),
      region:     json['region'] as String? ?? '',
      title:      json['title'] as String? ?? '',
      question:   questionText,
      type:       json['type'] as String? ?? 'poll',
      status:     json['status'] as String? ?? 'active',
      questions:  [pollQuestion],
      totalVotes: json['total_votes'] as int? ?? 0,
      hasVoted:   false,
      endDate:    json['end_date'] as String? ?? '',
    );
  }

  Poll copyWith({bool? hasVoted, int? totalVotes, List<PollQuestion>? questions, String? status}) {
    return Poll(
      id:         id,
      region:     region,
      title:      title,
      question:   question,
      type:       type,
      status:     status ?? this.status,
      questions:  questions ?? this.questions,
      totalVotes: totalVotes ?? this.totalVotes,
      hasVoted:   hasVoted ?? this.hasVoted,
      endDate:    endDate,
    );
  }
}