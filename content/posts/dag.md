---
title: 'DAG'
summary: "A Directed Acyclic Graph in the wild"
description: "A DAG as a process executor"
date: 2026-12-03T20:26:49-06:00
toc: false
readTime: true
autonumber: true
math: false
tags: ["Go", "DAG", "JSON DSL"]
showTags: true
hideBackToTop: false
---

I recently read "System Design Interview - Volume 1". Not because I am looking for a job, or want to interview at Big Tech where one may encounter interview problems like the ones described in the book. No, it was mostly out of curiosity. I've been a developer for a while and was wondering if there is anything in this book that is completely new to me. The answer is mostly no. However, if I was forced to explain something like consistent hashing under pressure, off the top of my head, it goes without saying that it would not go well. Regardless, it was an interesting read. I did learn useful techniques around breaking down large problems into smaller ones using a rough outline.

One interesting thing that stood out to me in the "Design YouTube" was the concept of how they use a DAG model for transcoding videos. I won't go into much detail other than to say that a lot goes into taking an uploaded video and then serving that to the broader internet. The syntax they used looks like this

```groovy
    task {
        name "download-input"
        type "Download"
        input {
            url config.url
        }
        output {
            it ->
                context.inputVideo = it.file
        }
        next "transcode"
    }
    task {
        name "transcode"
        type "Transcode"
        input {
            input context.inputVideo
            config config.transConfig
        }
        output { it ->
            context.file = it.outputVideo
        }
    }
```

This stood out to me because I've been working in a system for the last two years whose core component is a DAG. Obviously, I don't know the implementation above, but aspects are similar. For example, there is the concept of "next", "name", and "type". These are nodes. They have required attributes, like "name" and "type", they take input, produce output and call the next node via "next". In the implementation I've been working in there is a concept of "start" and "end". This is the first node and once the DAG has been fully traversed at least one node needs to tell the processor the traversal is complete.

As I learned, this pattern is very powerful. A list of tasks needs to run in a certain order, they don't need (and probably shouldn't) to know about one another. In some ways this is similar to the "Chain of Responsibility" design pattern, but is more abstract in that you don't necessarily need custom code for every new thing. Since the list of work items is well defined and finite this structure works very well.

The specific project I have been on, the DAG exists within an AWS Step Function. The use case is there are around 30 or so microservices and they all have a responsibility in contributing to the final result. In this case, it is a credit card application. Instead of having these services talk to one another, the DAG acts as the intermediary, facilitating communication amongst the services. The flow is accepting an application id, and more or less passing that to the various services getting some bit of data back, then passing that data onto other services, so on and so forth. If the clients are all idempotent then this works really well. Thankfully that was the case. However, it still took me a long time to fully understand the approach. Possibly because it was my first endeavor into big enterprise software or because the approach was so novel to me or maybe because anytime you are dealing with a custom DSL there is a learning curve. In my case, it was some combination of all three. However, taking a step back from all the bells and whistles of the platform, the core idea of declaring nodes with actions, and traversing them isn't very difficult to grok. Even if you abstract it out into a custom DSL it still remains somewhat simple and in some cases interesting. 

Now before going any further, it should be acknowledged that there is a somewhat famous internet clip from a somewhat famous content creator where he elucidates the pitfalls of custom DSLs. He humorously pronounces JDSL as J-Diesel. The tool he is referring to and the tool I worked with, although not the same, coincidentally and perhaps even ironically are JSON DSLs. Although, on the team I was on we called it JSONlang, which if you read further will make more sense. I won't link the clip because it's hosted on YouTube and I promote mental health which is almost exclusively not found on social media. Anyway, it's funny and not hard to find if you're so inclined.

Anyway, back to the entire point of this post. Creating the core MVP of this massive, increasingly complicated system is actually pretty simple. I want to emphasize MVP here because even with AI, recreating all the functionality, dev tooling, web interfaces is a massive feat. Not to mention that this functionality is just one step in a much larger process so even if we can create a line for line replica it would be useless since this is very much a solution that only works in a very specific context. At the core there are only 4 primary components to this system and they are outlined below.

---
Node — the unit of work.  
An interface with one meaningful method: Execute. Each node receives the shared ExecutionContext, does its work, and returns a NodeResult containing its output and optionally the name of the next node to run. Everything is a node — HTTP calls, conditionals, transforms, and any custom type registered.

---
ExecutionContext — the shared process.  
A map of nodeName → output that grows as the flow runs. Nodes write their output into it via Set and read prior nodes' output via Resolve, which uses JSONPath (e.g. $.fetch_todo.title). It's the only way nodes communicate — there are no direct dependencies between node instances.

---
Registry + FlowConfig — the wiring layer.  
FlowConfig is a JSON description of the graph: which node is first, what type each node is, its params, and its next pointer (or done: true). The Registry maps type strings like "HTTP_CALL" to factory functions. NewEngine reads the config, calls the registry to build each node, validates that the graph is a DAG (no cycles, no dangling references), and produces a runnable Engine.

---
Engine — the traversal.  
A for loop that starts at startNode, calls Execute, stores the result in the context, then advances: if the node returned a dynamic NextNode (used by CONDITION for branching) it follows that; otherwise it follows the static next from config. It stops when it hits a node marked done: true or when there's no next to follow.

---

The validation step in the Registry component is technically the only thing that makes this a DAG. In it there is a validation that runs an algorithm to verify there are no cycles. As the graph being built is directed the two most well known algorithms to run are Kahn's and Three-Color. Both have the same time complexity. There may be benefits to using one versus the other, but that is outside the scope of this post, and well above my paygrade. In my personal opinion, Kahn's is more straightforward, but your mileage may vary. It seems trivial, but ensuring there are no cycles is crucial. On small graphs it's relatively simple to ensure there are no cycles, but as they grow, sometimes spanning multiple files, and many conditionals it no longer becomes a matter of visual verification. However, this is hidden from the user.

So what does this look like? Obviously it's going to be a JSON file, but in reality what is being built is an API. The goal is to provide an API that allows users to easily compose workflows. This is more or less a low or no code API. 

```json
{
  "name": "todo-pipeline",
  "startNode": "fetch_todo",
  "nodes": [
    {
      "name": "fetch_todo",
      "type": "HTTP_CALL",
      "next": "check_completed",
      "params": {
        "url": "https://jsonplaceholder.typicode.com/todos/$.input.id",
        "method": "GET",
        "timeoutMs": 5000
      }
    },
    {
      "name": "check_completed",
      "type": "CONDITION",
      "next": "report_done",
      "params": {
        "expression": "fetch_todo[\"completed\"] == true",
        "ifTrue": "report_done",
        "ifFalse": "report_pending"
      }
    },
    {
      "name": "report_done",
      "type": "TRANSFORM",
      "done": true,
      "params": {
        "mappings": [
          { "source_path": "$.fetch_todo.title", "dest_path": "title" },
          { "source_path": "$.fetch_todo.id",    "dest_path": "id"    }
        ]
      }
    },
    {
      "name": "report_pending",
      "type": "TRANSFORM",
      "done": true,
      "params": {
        "mappings": [
          { "source_path": "$.fetch_todo.title", "dest_path": "title" },
          { "source_path": "$.fetch_todo.id",    "dest_path": "id"    }
        ]
      }
    }
  ]
}
```

So there it is! A custom JSON DSL - a beloved enterprise pattern, subject of much ridicule and the butt of many jokes. People, including myself, have often wondered why anyone would take the approach? I can't speak for the world at large, but in the project I have been involved in, the answer is regulation. One of these files represents a moment in time that may need to be referenced at a later date. Yes, I know there is version control and with a lot of digging one could almost certainly get the exact code that was ran at an exact timestamp. But what is easier, digging through git history or having a static file? A file has many benefits in this scenario such as a name. And if you name your files sensibly, it might be something like `someDAGVersion1.json`. As your files add more functionality, new files become `Version2` and `Version3` so on and so forth. If this is plugged into some larger process like an AWS step function, it becomes trivial to view the logs and see exactly which version of the DAG was executed for a given trace ID.

However, a custom DSL is almost always a bad decision. Even the trivial example shown here is rigid and relies on user-defined JSON paths. Imagine if you wanted to write a simple filter or map function? That would require a new node type with custom code. In addition, you lose all type safety so mistakes that would be caught at compilation time remain unfound. Even with the HTTP_CALL node, that assumes you're calling a REST endpoint. What if you're consuming GraphQL? It's a massive undertaking to take this approach and without constant refinement and care will easily grow into something that is a rat's nest of bugs and bad times. All of this, and we haven't even talked about the two most important things in all of application development and those are error handling and testing. Imagine the HTTP call fails or there is a timeout. What do you show the user? The DSL doesn't account for errors so the engine is forced to panic, showing the user a massive stack trace. So now, your low/no code API is showing very low-level, code-related errors. Speaking from experience, it's not a good place to be.

Going back to JSONlang, if you're curious what the code looks like that runs this - you can find it [here](https://github.com/michaelginalick/dep-executor). The engine is written in Go, hints - JSONlang.

